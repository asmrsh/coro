# `coro`

Nanosecond-level stackful coroutine library for x86_64 Linux in **100% pure GAS assembly** (zero libc, zero runtime dependencies).

## API (`include/coro.inc`)

| Function | SysV ABI Signature | Description |
| --- | --- | --- |
| `coro_create` | `(rdi=entry, rsi=arg, rdx=stack_size) -> rax=Coro*` | Allocates an `mmap` stack (default 64 KiB) & initializes context |
| `coro_resume` | `(rdi=coro, rsi=val) -> rax=val` | Resumes coroutine, passing `val`; returns yielded or final return value |
| `coro_yield` | `(rdi=val) -> rax=val` | Suspends current coroutine and yields `val` back to caller |
| `coro_status` | `(rdi=coro) -> rax` | Returns `CORO_READY(0)`, `CORO_RUNNING(1)`, `CORO_SUSPENDED(2)`, `CORO_DEAD(3)` |
| `coro_destroy` | `(rdi=coro) -> rax` | Releases stack memory via `munmap` |

## Usage

```sh
asmr add coro
asmr build
```

## Build & Test

```sh
asmr build
as -I include -I .asmr/include tests/test_coro.s -o build/test_coro.o
ld -nostdlib -static build/test_coro.o build/libcoro.a -o build/test_coro
./build/test_coro
```

## Documentation

[Project documentation](https://asmrsh.github.io/coro/) is generated from the package manifest and assembly source. Run `asmr docs` to open the same reference locally.
