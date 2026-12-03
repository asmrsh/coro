# src/coro.s — Pure x86_64 Linux GAS stackful coroutine library (zero libc)
# Strict System V AMD64 ABI on all public `coro_*` entrypoints.
#
# Coro control block layout (stored at base of mmap'd stack region):
#   +0  : coro_rsp    (saved coroutine stack pointer)
#   +8  : caller_rsp  (saved caller stack pointer)
#   +16 : stack_base  (mmap base address)
#   +24 : stack_size  (mmap total byte length)
#   +32 : status      (0=READY, 1=RUNNING, 2=SUSPENDED, 3=DEAD)
#   +40 : entry       (void* (*entry)(void* arg, long first_val))
#   +48 : arg         (initial user argument)
#   +56 : prev_active (previous coro_current for nested coroutines)

.include "gas-macros/equ.inc"
.include "gas-macros/elf.inc"

gas_enum CORO_, 0, READY, RUNNING, SUSPENDED, DEAD
gas_equ CORO_, "DEFAULT_STACK, 65536", "SYS_MMAP, 9", "SYS_MUNMAP, 11"
.equ CORO_PROT_RW,      3        # PROT_READ | PROT_WRITE
.equ CORO_MAP_PRIV_ANON, 0x22    # MAP_PRIVATE | MAP_ANONYMOUS
.equ CORO_MIN_STACK,    8192

.section .bss
.align 8
coro_current:
    .space 8

.section .text

# ============================================================================
# Internal trampoline entered on first coro_resume:
#   %r12 = Coro* (pre-loaded in initial synthetic frame)
#   %rax = first value passed to coro_resume
# ============================================================================
coro_trampoline:
    movq  48(%r12), %rdi        # arg
    movq  %rax, %rsi            # first resume value
    movq  40(%r12), %rcx        # entry function pointer
    subq  $8, %rsp              # align stack to 16 bytes before call
    call  *%rcx
    addq  $8, %rsp

    # Natural return: mark DEAD, restore coro_current, switch back to caller
    movq  $CORO_DEAD, 32(%r12)
    movq  56(%r12), %rcx
    movq  %rcx, coro_current(%rip)
    movq  8(%r12), %rsp         # asff: allow
    popq  %r15                  # asff: allow
    popq  %r14                  # asff: allow
    popq  %r13                  # asff: allow
    popq  %r12                  # asff: allow
    popq  %rbp                  # asff: allow
    popq  %rbx                  # asff: allow
    ret                         # asff: allow

# ============================================================================
# coro_create(rdi=entry, rsi=arg, rdx=stack_size) -> rax = Coro* (or 0)
# ============================================================================
.gas_comdat coro_create
.globl coro_create
coro_create:
    pushq %rbx
    pushq %r12
    pushq %r13

    movq  %rdi, %r12            # entry
    movq  %rsi, %r13            # arg
    movq  %rdx, %rbx            # requested stack_size

    testq %rbx, %rbx
    jnz   .Lcc_check_min
    movq  $CORO_DEFAULT_STACK, %rbx
.Lcc_check_min:
    cmpq  $CORO_MIN_STACK, %rbx
    jae   .Lcc_align
    movq  $CORO_MIN_STACK, %rbx
.Lcc_align:
    addq  $4095, %rbx
    andq  $-4096, %rbx

    # mmap(NULL, stack_size, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    movq  $CORO_SYS_MMAP, %rax
    xorq  %rdi, %rdi
    movq  %rbx, %rsi
    movq  $CORO_PROT_RW, %rdx
    movq  $CORO_MAP_PRIV_ANON, %r10
    movq  $-1, %r8
    xorq  %r9, %r9
    syscall
    cmpq  $-4095, %rax
    jae   .Lcc_fail

    # Initialize Coro header at base (%rax)
    movq  %rax, 16(%rax)        # stack_base
    movq  %rbx, 24(%rax)        # stack_size
    movq  $CORO_READY, 32(%rax)
    movq  %r12, 40(%rax)        # entry
    movq  %r13, 48(%rax)        # arg
    movq  $0, 56(%rax)          # prev_active

    # Build initial synthetic stack frame at top of stack:
    #   [top - 8]  = coro_trampoline (return address)
    #   [top - 16] = rbx (0)
    #   [top - 24] = rbp (0)
    #   [top - 32] = r12 (Coro*)
    #   [top - 40] = r13 (0)
    #   [top - 48] = r14 (0)
    #   [top - 56] = r15 (0)
    leaq  (%rax,%rbx,1), %rcx
    andq  $-16, %rcx
    subq  $56, %rcx
    leaq  coro_trampoline(%rip), %rdx
    movq  %rdx, 48(%rcx)
    movq  $0, 40(%rcx)          # rbx
    movq  $0, 32(%rcx)          # rbp
    movq  %rax, 24(%rcx)        # r12 = Coro*
    movq  $0, 16(%rcx)          # r13
    movq  $0, 8(%rcx)           # r14
    movq  $0, 0(%rcx)           # r15
    movq  %rcx, 0(%rax)         # coro_rsp
    movq  $0, 8(%rax)           # caller_rsp

    popq  %r13
    popq  %r12
    popq  %rbx
    ret

.Lcc_fail:
    xorq  %rax, %rax
    popq  %r13
    popq  %r12
    popq  %rbx
    ret

# ============================================================================
# coro_resume(rdi=coro, rsi=val) -> rax = yielded value or final return value
# ============================================================================
.gas_comdat coro_resume
.globl coro_resume
coro_resume:
    cmpq  $CORO_DEAD, 32(%rdi)
    je    .Lcr_dead

    pushq %rbx
    pushq %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movq  coro_current(%rip), %rcx
    movq  %rcx, 56(%rdi)        # save prev_active
    movq  %rdi, coro_current(%rip)
    movq  $CORO_RUNNING, 32(%rdi)

    movq  %rsp, 8(%rdi)         # save caller_rsp
    movq  %rsi, %rax            # pass val in %rax across switch
    movq  0(%rdi), %rsp         # asff: allow

    popq  %r15
    popq  %r14
    popq  %r13
    popq  %r12
    popq  %rbp
    popq  %rbx
    ret

.Lcr_dead:
    xorq  %rax, %rax
    ret

# ============================================================================
# coro_yield(rdi=val) -> rax = value passed to next coro_resume
# ============================================================================
.gas_comdat coro_yield
.globl coro_yield
coro_yield:
    movq  coro_current(%rip), %rcx
    testq %rcx, %rcx
    jz    .Lcy_none

    pushq %rbx
    pushq %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movq  $CORO_SUSPENDED, 32(%rcx)
    movq  56(%rcx), %rdx
    movq  %rdx, coro_current(%rip)

    movq  %rsp, 0(%rcx)         # save coro_rsp
    movq  %rdi, %rax            # return yield val in %rax to caller
    movq  8(%rcx), %rsp         # asff: allow

    popq  %r15
    popq  %r14
    popq  %r13
    popq  %r12
    popq  %rbp
    popq  %rbx
    ret

.Lcy_none:
    movq  %rdi, %rax
    ret

# ============================================================================
# coro_status(rdi=coro) -> rax = status
# ============================================================================
.gas_comdat coro_status
.globl coro_status
coro_status:
    movq  32(%rdi), %rax
    ret

# ============================================================================
# coro_destroy(rdi=coro) -> rax = 0 on success
# ============================================================================
.gas_comdat coro_destroy
.globl coro_destroy
coro_destroy:
    testq %rdi, %rdi
    jz    .Lcd_ok
    movq  24(%rdi), %rsi        # stack_size
    movq  16(%rdi), %rdi        # stack_base
    movq  $CORO_SYS_MUNMAP, %rax
    syscall
    ret
.Lcd_ok:
    xorq  %rax, %rax
    ret
