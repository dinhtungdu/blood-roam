// Runs the page's own scripts in QuickJS, for tests. All it knows is how to make an engine, to hand it a line and take one back, and to call the page side of a plugin,
// which in a browser would be WebAssembly. What a page is, is in dom.blood.
#include "../../codemode/sandbox/quickjs/quickjs.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint64_t (*Draw)(const uint8_t *name, size_t name_len, const uint8_t *in, size_t in_len, uint8_t *out, size_t room);

typedef struct {
    JSRuntime *rt;
    JSContext *ctx;
    JSValue hear;
    int64_t now_ns;
    Draw draw;
    char *core, *said; // the text of core.js, and what came of the last call
    size_t core_len, said_len;
} Page;

static int64_t now(void *opaque) { return ((Page *)opaque)->now_ns; }
static int utc(void *opaque, int64_t time) { return 0; }
static int numbers(void *opaque, uint8_t *buf, size_t len) {
    memset(buf, 7, len);
    return 0;
}

static Page *page_of(JSContext *c) { return JS_GetRuntimeOpaque(JS_GetRuntime(c)); }

static char *copy(const char *text, size_t len) {
    char *out = malloc(len + 1);
    memcpy(out, text, len);
    out[len] = 0; // the parser wants a zero at the end
    return out;
}

static void say(Page *p, const char *text, size_t len) {
    free(p->said);
    p->said = copy(text, len);
    p->said_len = len;
}

// An error that nothing caught, with where it was. The line begins with "!", as no JSON does.
static void failed(Page *p, JSContext *c) {
    JSValue error = JS_GetException(c), stack = JS_GetPropertyStr(c, error, "stack");
    const char *why = JS_ToCString(c, error), *where = JS_ToCString(c, stack);
    char out[4000];
    int n = snprintf(out, sizeof(out), "!%s\n%s", why ? why : "", where ? where : "");
    say(p, out, n < (int)sizeof(out) ? n : (int)sizeof(out) - 1);
    JS_FreeCString(c, why);
    JS_FreeCString(c, where);
    JS_FreeValue(c, stack);
    JS_FreeValue(c, error);
}

// jobs(): what promises left to do. The error of one that failed.
static JSValue js_jobs(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    JSContext *at;
    while (JS_IsJobPending(JS_GetRuntime(c)))
        if (JS_ExecutePendingJob(JS_GetRuntime(c), &at) < 0) return JS_GetException(at);
    return JS_UNDEFINED;
}

// clock(ms)
static JSValue js_clock(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    double ms;
    if (JS_ToFloat64(c, &ms, argv[0])) return JS_EXCEPTION;
    page_of(c)->now_ns = (int64_t)(ms * 1000000);
    return JS_UNDEFINED;
}

// part(name, memory, from, length, to, room): what `part` of a plugin's code does with the memory.
static JSValue js_part(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t name_len, size;
    int64_t from, len, to, room;
    uint8_t *memory = JS_GetArrayBuffer(c, &size, argv[1]);
    if (!memory || JS_ToInt64(c, &from, argv[2]) || JS_ToInt64(c, &len, argv[3]) || JS_ToInt64(c, &to, argv[4]) || JS_ToInt64(c, &room, argv[5])) return JS_EXCEPTION;
    if (from < 0 || len < 0 || to < 0 || room < 0 || (size_t)(from + len) > size || (size_t)(to + room) > size) return JS_ThrowRangeError(c, "outside of the memory");
    const char *name = JS_ToCStringLen(c, &name_len, argv[0]);
    if (!name) return JS_EXCEPTION;
    uint64_t need = page_of(c)->draw((const uint8_t *)name, name_len, memory + from, len, memory + to, room);
    JS_FreeCString(c, name);
    // As a trap of WebAssembly it can be caught, which an InternalError here can't.
    return need == UINT64_MAX ? JS_ThrowRangeError(c, "unreachable") : JS_NewInt64(c, need);
}

// encode(text) and decode(memory, from, to): between a text and its bytes.
static JSValue js_encode(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t len;
    const char *text = JS_ToCStringLen(c, &len, argv[0]);
    if (!text) return JS_EXCEPTION;
    JSValue out = JS_NewArrayBufferCopy(c, (const uint8_t *)text, len);
    JS_FreeCString(c, text);
    return out;
}
static JSValue js_decode(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t size;
    int64_t from, to;
    uint8_t *memory = JS_GetArrayBuffer(c, &size, argv[0]);
    if (JS_ToInt64(c, &from, argv[1]) || JS_ToInt64(c, &to, argv[2])) return JS_EXCEPTION;
    return from < to && memory && (size_t)to <= size ? JS_NewStringLen(c, (char *)memory + from, to - from) : JS_NewString(c, "");
}

static JSValue js_script(JSContext *c, JSValueConst self, int argc, JSValueConst *argv);
static JSValue js_realm(JSContext *c, JSValueConst self, int argc, JSValueConst *argv);

static JSContext *context(Page *p) {
    JSContext *c = JS_NewContext(p->rt);
    JS_AddPerformance(c);
    return c;
}

static JSValue native(JSContext *c) {
    JSValue out = JS_NewObject(c);
    JS_SetPropertyStr(c, out, "jobs", JS_NewCFunction(c, js_jobs, "jobs", 0));
    JS_SetPropertyStr(c, out, "clock", JS_NewCFunction(c, js_clock, "clock", 1));
    JS_SetPropertyStr(c, out, "part", JS_NewCFunction(c, js_part, "part", 6));
    JS_SetPropertyStr(c, out, "encode", JS_NewCFunction(c, js_encode, "encode", 1));
    JS_SetPropertyStr(c, out, "decode", JS_NewCFunction(c, js_decode, "decode", 3));
    JS_SetPropertyStr(c, out, "script", JS_NewCFunction(c, js_script, "script", 3));
    JS_SetPropertyStr(c, out, "realm", JS_NewCFunction(c, js_realm, "realm", 1));
    return out;
}

// script(code, file, module): runs a script of the window it is called in.
static JSValue js_script(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    size_t len;
    const char *code = JS_ToCStringLen(c, &len, argv[0]), *file = JS_ToCString(c, argv[1]);
    JSValue out = code && file ? JS_Eval(c, code, len, file, JS_ToBool(c, argv[2]) ? JS_EVAL_TYPE_MODULE : JS_EVAL_TYPE_GLOBAL) : JS_EXCEPTION;
    JS_FreeCString(c, code);
    JS_FreeCString(c, file);
    return out;
}

// realm(code): another window, such as the one of a frame. `code` is a function that gets what `native` has there, and its answer is given back.
static JSValue js_realm(JSContext *c, JSValueConst self, int argc, JSValueConst *argv) {
    JSContext *other = context(page_of(c));
    size_t len;
    const char *code = JS_ToCStringLen(c, &len, argv[0]);
    JSValue make = JS_Eval(other, code, len, "dom.js", JS_EVAL_TYPE_GLOBAL), its = native(other);
    JS_FreeCString(c, code);
    JSValue out = JS_IsException(make) ? make : JS_Call(other, make, JS_UNDEFINED, 1, (JSValueConst *)&its);
    if (JS_IsException(out)) out = JS_Throw(c, JS_GetException(other));
    JS_FreeValue(other, its);
    JS_FreeValue(other, make);
    JS_FreeContext(other); // what was made there keeps it
    return out;
}

static JSModuleDef *load(JSContext *c, const char *name, void *opaque) {
    Page *p = opaque;
    JSValue code = JS_Eval(c, p->core, p->core_len, name, JS_EVAL_TYPE_MODULE | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(code)) return NULL;
    JSModuleDef *out = JS_VALUE_GET_PTR(code);
    JS_FreeValue(c, code);
    return out;
}

// `dom` is a function that makes the window and answers what hears the lines. `core` is the only module that the page's script asks for.
uint64_t pt_open(const char *dom, size_t dom_len, const char *core, size_t core_len, Draw draw) {
    Page *p = calloc(1, sizeof(Page));
    p->draw = draw;
    p->core = copy(core, core_len);
    p->core_len = core_len;
    JSRuntimeOptions how = { .version = JS_RUNTIME_OPTIONS_VERSION, .random_bytes = numbers, .realtime_clock = now, .monotonic_clock = now, .timezone_offset = utc, .clock_opaque = p };
    p->rt = JS_NewRuntime3(&how);
    JS_SetRuntimeOpaque(p->rt, p);
    JS_SetMaxStackSize(p->rt, 1 << 20);
    JS_SetModuleLoaderFunc(p->rt, NULL, load, p);
    p->ctx = context(p);
    char *text = copy(dom, dom_len);
    JSValue make = JS_Eval(p->ctx, text, dom_len, "dom.js", JS_EVAL_TYPE_GLOBAL), its = native(p->ctx);
    free(text);
    p->hear = JS_IsException(make) ? JS_EXCEPTION : JS_Call(p->ctx, make, JS_UNDEFINED, 1, (JSValueConst *)&its);
    if (JS_IsException(p->hear)) failed(p, p->ctx);
    else say(p, "null", 4);
    JS_FreeValue(p->ctx, its);
    JS_FreeValue(p->ctx, make);
    return (uint64_t)(uintptr_t)p;
}

// Hands a line to the page and keeps what it answers for `pt_said`. Answers how long that is.
uint64_t pt_hear(uint64_t page, const char *line, size_t len) {
    Page *p = (Page *)(uintptr_t)page;
    JS_UpdateStackTop(p->rt);
    JSValue arg = JS_NewStringLen(p->ctx, line, len);
    JSValue out = JS_Call(p->ctx, p->hear, JS_UNDEFINED, 1, (JSValueConst *)&arg);
    size_t size;
    const char *text = JS_IsException(out) ? NULL : JS_ToCStringLen(p->ctx, &size, out);
    if (text) say(p, text, size);
    else failed(p, p->ctx);
    JS_FreeCString(p->ctx, text);
    JS_FreeValue(p->ctx, out);
    JS_FreeValue(p->ctx, arg);
    return p->said_len;
}

uint64_t pt_said(uint64_t page, char *out, size_t room) {
    Page *p = (Page *)(uintptr_t)page;
    memcpy(out, p->said, room < p->said_len ? room : p->said_len);
    return p->said_len;
}

void pt_close(uint64_t page) {
    Page *p = (Page *)(uintptr_t)page;
    JS_FreeValue(p->ctx, p->hear);
    JS_FreeContext(p->ctx);
    JS_FreeRuntime(p->rt);
    free(p->core);
    free(p->said);
    free(p);
}
