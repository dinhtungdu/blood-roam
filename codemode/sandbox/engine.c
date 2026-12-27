// Runs one script in QuickJS. All it knows is how to make the engine, hand it a line and write a line.
// What the lines mean is in bridge.blood.
#include "quickjs/quickjs.h"
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __APPLE__
#include <malloc/malloc.h>
#define malloc_usable_size malloc_size
#else
#include <malloc.h>
#endif

static JSRuntime *rt;
static JSContext *ctx;
static JSValue give, idle;
static int64_t started_ns, now_ns;
static uint64_t random_state;
static pid_t parent;

// Counts the script's memory. QuickJS can do that too, but then there is no room left to make the error in, and the
// script fails with "null". So once it is full, there is a little more. The script can't go on: this error is never caught.
#define SPARE (4 << 20)
static size_t used, heap_limit;
static bool full;

static bool room(size_t more) {
    if (used + more <= heap_limit + (full ? SPARE : 0)) return true;
    full = true;
    return false;
}

static void *count(void *p) {
    if (p) used += malloc_usable_size(p);
    return p;
}

static void *js_get(void *opaque, size_t size) { return room(size) ? count(malloc(size)) : NULL; }
static void *js_get_clean(void *opaque, size_t n, size_t size) { return room(n * size) ? count(calloc(n, size)) : NULL; }
static void js_let_go(void *opaque, void *p) {
    if (p) used -= malloc_usable_size(p);
    free(p);
}
static void *js_resize(void *opaque, void *p, size_t size) {
    size_t old = p ? malloc_usable_size(p) : 0;
    if (size > old && !room(size - old)) return NULL;
    void *out = realloc(p, size);
    if (out || size == 0) used -= old;
    return count(out);
}
static size_t js_size(const void *p) { return malloc_usable_size((void *)p); }

static const JSMallocFunctions memory = { js_get_clean, js_get, js_let_go, js_resize, js_size };

static void put(const char *text, size_t len) {
    while (len > 0) {
        ssize_t n = write(1, text, len);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) _exit(0); // nobody reads this any more
        text += n;
        len -= n;
    }
}

// Something the script has no hand in went wrong, such as no memory left to tell of it.
static _Noreturn void crash(const char *what) {
    const char *why = NULL;
    size_t limit = heap_limit;
    if (ctx) {
        JSValue error = JS_GetException(ctx);
        heap_limit += SPARE;
        why = JS_ToCString(ctx, error);
    }
    char out[600];
    if (full) {
        int n = snprintf(out, sizeof(out), "{\"kind\":\"failed\",\"name\":\"InternalError\",\"text\":\"out of memory. A script gets %zu MB.\"}\n", limit >> 20);
        put(out, n);
        _exit(0);
    }
    size_t n = snprintf(out, sizeof(out), "{\"kind\":\"crash\",\"text\":\"%s", what);
    if (why) n += snprintf(out + n, sizeof(out) - n, ": ");
    for (const char *c = why; c && *c && n < sizeof(out) - 8; c++)
        out[n++] = *c < 32 || *c > 126 || *c == '"' || *c == '\\' ? '?' : *c;
    n += snprintf(out + n, sizeof(out) - n, "\"}\n");
    put(out, n);
    _exit(0);
}

// QuickJS asks this now and then while a script runs. The agent kills this program when it has had enough, and a
// script that never waits has to notice by itself that the agent is gone.
static int still_wanted(JSContext *c, void *opaque) {
    if (getppid() != parent) _exit(0);
    return 0;
}

static int64_t wall(void *opaque) { return now_ns; }
static int64_t since(void *opaque) { return now_ns - started_ns; }
static int utc(void *opaque, int64_t time) { return 0; }

// splitmix64. The same seed gives a script the same numbers again.
static int numbers(void *opaque, uint8_t *buf, size_t len) {
    while (len > 0) {
        uint64_t z = (random_state += 0x9E3779B97F4A7C15);
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EB;
        z ^= z >> 31;
        size_t n = len < 8 ? len : 8;
        memcpy(buf, &z, n);
        buf += n;
        len -= n;
    }
    return 0;
}

// send(text, last)
static JSValue js_send(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t len;
    const char *text = JS_ToCStringLen(c, &len, argv[0]);
    if (!text) return JS_EXCEPTION;
    put(text, len);
    put("\n", 1);
    if (JS_ToBool(c, argv[1])) _exit(0);
    JS_FreeCString(c, text);
    return JS_UNDEFINED;
}

// compile(code): what the code comes to, with the file name the script's errors show.
static JSValue js_compile(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t len;
    const char *code = JS_ToCStringLen(c, &len, argv[0]);
    if (!code) return JS_EXCEPTION;
    JSValue out = JS_Eval(c, code, len, "codemode.js", JS_EVAL_TYPE_GLOBAL);
    JS_FreeCString(c, code);
    return out;
}

// clock(ms). It never goes back.
static JSValue js_clock(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    int64_t ms;
    if (JS_ToInt64(c, &ms, argv[0])) return JS_EXCEPTION;
    if (ms * 1000000 > now_ns) now_ns = ms * 1000000;
    return JS_UNDEFINED;
}

// Runs what is ready to go on, and says when the script waits.
static void drain(void) {
    JSContext *c;
    for (int jobs = 1; JS_IsJobPending(rt); jobs++) {
        if (JS_ExecutePendingJob(rt, &c) < 0) crash("The script stopped");
        if (jobs % 50 == 0) still_wanted(ctx, NULL);
    }
    JSValue out = JS_Call(ctx, idle, JS_UNDEFINED, 0, NULL);
    if (JS_IsException(out)) crash("The sandbox failed");
    JS_FreeValue(ctx, out);
}

static JSValue text(const char *s, size_t len) {
    JSValue out = JS_NewStringLen(ctx, s, len);
    if (JS_IsException(out)) crash("The sandbox failed");
    return out;
}

static JSValue evaluate(const char *code, size_t len, const char *file) {
    char *copy = js_malloc(ctx, len + 1); // the parser wants a zero at the end
    if (!copy) crash("The sandbox failed");
    memcpy(copy, code, len);
    copy[len] = 0;
    JSValue out = JS_Eval(ctx, copy, len, file, JS_EVAL_TYPE_GLOBAL);
    js_free(ctx, copy);
    if (JS_IsException(out)) crash("The sandbox failed");
    return out;
}

static uint32_t fnv(uint32_t hash, const char *s, size_t len) {
    for (size_t i = 0; i < len; i++) hash = (hash ^ (uint8_t)s[i]) * 0x01000193;
    return hash;
}

void cm_begin(uint64_t heap, uint64_t stack, uint32_t seed, int64_t started_ms, const char *prelude, size_t prelude_len,
              const char *bridge, size_t bridge_len, const char *start, size_t start_len) {
    parent = getppid();
    started_ns = now_ns = started_ms * 1000000;
    random_state = seed;
    heap_limit = heap;
    JSRuntimeOptions how = { .version = JS_RUNTIME_OPTIONS_VERSION, .malloc_functions = &memory, .random_bytes = numbers, .realtime_clock = wall, .monotonic_clock = since, .timezone_offset = utc };
    rt = JS_NewRuntime3(&how);
    if (!rt) crash("QuickJS could not start");
    JS_SetMaxStackSize(rt, stack);
    JS_SetInterruptHandler(rt, still_wanted, NULL);
    JSContext *c = JS_NewContextRaw(rt);
    // All but WeakRef and FinalizationRegistry, which tell when memory was cleaned up. That isn't the same each time.
    if (!c || JS_AddIntrinsicBaseObjects(c) || JS_AddIntrinsicDate(c) || JS_AddIntrinsicEval(c) || JS_AddIntrinsicRegExp(c) ||
        JS_AddIntrinsicJSON(c) || JS_AddIntrinsicProxy(c) || JS_AddIntrinsicMapSet(c) || JS_AddIntrinsicTypedArrays(c) ||
        JS_AddIntrinsicPromise(c) || JS_AddIntrinsicAToB(c) || JS_AddPerformance(c))
        crash("QuickJS could not start");
    ctx = c;
    char engine[200];
    int n = snprintf(engine, sizeof(engine), "quickjs-ng %s, code %08x, heap %llu, stack %llu", JS_GetVersion(),
                     fnv(fnv(0x811c9dc5, prelude, prelude_len), bridge, bridge_len), (unsigned long long)heap, (unsigned long long)stack);
    JSValue make = evaluate(bridge, bridge_len, "codemode-prelude.js");
    JSValue args[] = {
        JS_NewCFunction(ctx, js_send, "send", 2), JS_NewCFunction(ctx, js_compile, "compile", 1), JS_NewCFunction(ctx, js_clock, "clock", 1),
        evaluate(prelude, prelude_len, "codemode-prelude.js"), text(start, start_len), text(engine, n),
    };
    JSValue made = JS_Call(ctx, make, JS_UNDEFINED, 6, args);
    if (JS_IsException(made)) crash("The sandbox failed");
    for (int i = 0; i < 6; i++) JS_FreeValue(ctx, args[i]);
    JS_FreeValue(ctx, make);
    give = JS_GetPropertyStr(ctx, made, "give");
    idle = JS_GetPropertyStr(ctx, made, "idle");
    JS_FreeValue(ctx, made);
    drain();
}

void cm_give(const char *line, size_t len) {
    JS_UpdateStackTop(rt);
    JSValue arg = text(line, len);
    JSValue out = JS_Call(ctx, give, JS_UNDEFINED, 1, &arg);
    if (JS_IsException(out)) crash("The sandbox failed");
    JS_FreeValue(ctx, arg);
    JS_FreeValue(ctx, out);
    drain();
}
