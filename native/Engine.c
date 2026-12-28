// 两端使用带显式长度的 UTF-16，Git 的 NUL 分隔符不会截断。@author liy
#include <moonbit.h>
#include <string.h>

typedef const uint16_t *(*host_fn)(const uint16_t *, int, const uint16_t *, int, int *);
extern moonbit_string_t engine_dispatch(moonbit_string_t input);
static host_fn callback;
static int initialized;

static moonbit_string_t copy_string(const uint16_t *data, int len) {
    moonbit_string_t text = moonbit_make_string_raw(len);
    if (len > 0) { memcpy(text, data, sizeof(uint16_t) * len); }
    return text;
}

// 入参仅在回调期间借用，托管端的返回缓存只复制一次。
moonbit_string_t diffpine_host(moonbit_string_t name, moonbit_string_t args) {
    int len = 0;
    const uint16_t *text = callback(name, Moonbit_array_length(name),
        args, Moonbit_array_length(args), &len);
    return copy_string(text, len);
}

// 宿主串行进入，所有调用共享引擎初始化，无仓库级全局状态。
__declspec(dllexport) moonbit_string_t dp_run(const uint16_t *text, int size,
                                              host_fn host, int *length) {
    if (!initialized) { moonbit_init(); initialized = 1; }
    // 写入前重读快照时，宿主会同步调用同一解析器。返回后继续上一层回调。
    host_fn outer = callback;
    callback = host;
    moonbit_string_t output = engine_dispatch(copy_string(text, size));
    callback = outer;
    *length = Moonbit_array_length(output);
    return output;
}

__declspec(dllexport) void dp_release(moonbit_string_t result) {
    moonbit_decref(result);
}
