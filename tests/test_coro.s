# tests/test_coro.s — Verifies multi-coroutine alternating yield/resume,
# bidirectional value passing, natural return, status transitions & destroy.

.include "asmr-reuse/gas-macros/gas_push.inc"
.include "asmr-reuse/gas-macros/gas_pop.inc"
.include "asmr-reuse/gas-macros/gas_ascii_len.inc"
.include "coro.inc"

.section .rodata
gas_ascii_len msg_ok, "✓ coro test passed: 2 coroutines alternated yield/resume, passed args & values, returned cleanly, destroyed\n"

gas_ascii_len msg_fail, "✗ coro test FAILED\n"

.section .text

# Coroutine A: arg = base (100), receives resume values, yields base+1, base+10+v1, returns base+v2
coro_worker_a:
    gas_push r12, r13
    movq  %rdi, %r12            # r12 = 100
    movq  %rsi, %r13            # r13 = first resume val (5)

    leaq  1(%r12,%r13,1), %rdi  # yield 106
    call  coro_yield
    # rax = 7
    addq  %rax, %r12            # r12 = 107
    leaq  10(%r12), %rdi        # yield 117
    call  coro_yield
    # rax = 9
    addq  %rax, %r12            # final return = 116
    movq  %r12, %rax
    gas_pop r13, r12
    ret

# Coroutine B: arg = 200, yields 200*2=400, returns 400 + resume_val
coro_worker_b:
    pushq %r12
    movq  %rdi, %r12            # 200
    addq  %r12, %r12            # 400
    movq  %r12, %rdi
    call  coro_yield            # yields 400, receives 23
    addq  %r12, %rax            # returns 423
    popq  %r12
    ret

.globl _start
_start:
    # Create Coroutine A (arg=100, default stack=0)
    leaq  coro_worker_a(%rip), %rdi
    movq  $100, %rsi
    xorq  %rdx, %rdx
    call  coro_create
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r12            # coro A

    # Create Coroutine B (arg=200, stack=16384)
    leaq  coro_worker_b(%rip), %rdi
    movq  $200, %rsi
    movq  $16384, %rdx
    call  coro_create
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r13            # coro B

    # Check initial READY status
    movq  %r12, %rdi
    call  coro_status
    cmpq  $CORO_READY, %rax
    jne   .Lfail

    # Step 1: resume A(5) -> expect 106
    movq  %r12, %rdi
    movq  $5, %rsi
    call  coro_resume
    cmpq  $106, %rax
    jne   .Lfail

    # Step 2: resume B(0) -> expect 400 (interleaved!)
    movq  %r13, %rdi
    xorq  %rsi, %rsi
    call  coro_resume
    cmpq  $400, %rax
    jne   .Lfail

    # Step 3: resume A(7) -> expect 117
    movq  %r12, %rdi
    movq  $7, %rsi
    call  coro_resume
    cmpq  $117, %rax
    jne   .Lfail

    # Step 4: resume B(23) -> natural return 423
    movq  %r13, %rdi
    movq  $23, %rsi
    call  coro_resume
    cmpq  $423, %rax
    jne   .Lfail

    # Verify B is DEAD
    movq  %r13, %rdi
    call  coro_status
    cmpq  $CORO_DEAD, %rax
    jne   .Lfail

    # Step 5: resume A(9) -> natural return 116
    movq  %r12, %rdi
    movq  $9, %rsi
    call  coro_resume
    cmpq  $116, %rax
    jne   .Lfail

    # Verify A is DEAD & resuming DEAD returns 0 safely
    movq  %r12, %rdi
    call  coro_status
    cmpq  $CORO_DEAD, %rax
    jne   .Lfail
    movq  %r12, %rdi
    movq  $99, %rsi
    call  coro_resume
    testq %rax, %rax
    jnz   .Lfail

    # Destroy both coroutines (munmap)
    movq  %r12, %rdi
    call  coro_destroy
    testq %rax, %rax
    jnz   .Lfail
    movq  %r13, %rdi
    call  coro_destroy
    testq %rax, %rax
    jnz   .Lfail

    # Print success & exit 0
    movq  $1, %rax
    movq  $1, %rdi
    leaq  msg_ok(%rip), %rsi
    movq  $msg_ok_len, %rdx
    syscall
    movq  $60, %rax
    xorq  %rdi, %rdi
    syscall

.Lfail:
    movq  $1, %rax
    movq  $2, %rdi
    leaq  msg_fail(%rip), %rsi
    movq  $msg_fail_len, %rdx
    syscall
    movq  $60, %rax
    movq  $1, %rdi
    syscall
