.ifndef CORO_CORO_INC
.equ CORO_CORO_INC, 1

.include "gas-macros/equ.inc"

gas_enum CORO_, 0, READY, RUNNING, SUSPENDED, DEAD
.equ CORO_DEFAULT_STACK, 65536

.endif
