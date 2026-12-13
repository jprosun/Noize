// Hàm nguyên tử nhỏ cho hàng đợi một ghi một đọc và seqlock của NoizeDSP. Chủ sở hữu: lead.
// Thay cho OSMemoryBarrier() đã deprecated; không phải thư viện ngoài.
#ifndef CNOIZE_ATOMICS_H
#define CNOIZE_ATOMICS_H

#include <stdint.h>

static inline int64_t noize_load_acquire(const int64_t *pointer) {
    return __atomic_load_n(pointer, __ATOMIC_ACQUIRE);
}

static inline void noize_store_release(int64_t *pointer, int64_t value) {
    __atomic_store_n(pointer, value, __ATOMIC_RELEASE);
}

static inline int64_t noize_load_relaxed(const int64_t *pointer) {
    return __atomic_load_n(pointer, __ATOMIC_RELAXED);
}

static inline void noize_fence_acquire(void) {
    __atomic_thread_fence(__ATOMIC_ACQUIRE);
}

static inline void noize_fence_release(void) {
    __atomic_thread_fence(__ATOMIC_RELEASE);
}

static inline void noize_fence_seq_cst(void) {
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
}

#endif
