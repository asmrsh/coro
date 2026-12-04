.ifndef CORO_CORO_INC
.equ CORO_CORO_INC, 1

# coro — Pure x86_64 Linux GAS stackful coroutine library (System V AMD64 ABI)
# Status constants
.equ CORO_READY,     0
.equ CORO_RUNNING,   1
.equ CORO_SUSPENDED, 2
.equ CORO_DEAD,      3

# Default stack size (64 KiB)
.equ CORO_DEFAULT_STACK, 65536

# External symbols (linked via build/libcoro.a or .asmr/lib/libcoro.a):
#   coro_create(rdi=entry_fn, rsi=arg, rdx=stack_size) -> rax = Coro* (0 on error)
#   coro_resume(rdi=coro, rsi=send_val)                -> rax = yielded or return value
#   coro_yield(rdi=yield_val)                          -> rax = next resume send_val
#   coro_status(rdi=coro)                              -> rax = CORO_* status
#   coro_destroy(rdi=coro)                             -> rax = 0 on success

.endif
