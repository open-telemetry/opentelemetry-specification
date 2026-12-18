# Process Context Sharing

**Status**: [Development](../document-status.md)

<details>
<summary>Table of Contents</summary>

<!-- START doctoc -->

- [Overview](#overview)
- [Process Context Format](#process-context-format)
  * [Header](#header)
  * [Payload](#payload)
- [Publication Protocol](#publication-protocol)
- [Reading Protocol](#reading-protocol)
- [Updating Protocol](#updating-protocol)
- [SDK Configuration](#sdk-configuration)
- [Interaction with Existing Functionality](#interaction-with-existing-functionality)

<!-- END doctoc -->

</details>

## Overview

Process Context Sharing allows OpenTelemetry SDKs to publish process-level information for access by out-of-process readers, such as the OpenTelemetry eBPF Profiler or [OpenTelemetry eBPF Instrumentation (OBI)][obi].

SDK support for Process Context Sharing is OPTIONAL.

This mechanism relies on Linux-specific features (`mmap`, `prctl`, `/proc`) and requires external readers to run on the same host as the instrumented process with sufficient privileges to access the process's memory mappings and read target process memory.

External readers like the OpenTelemetry eBPF Profiler and OBI operate outside the instrumented process and cannot access resource attributes configured within OpenTelemetry SDKs. This can prevent telemetry collected externally from being correlated with telemetry produced by the SDK, particularly when attributes such as `service.instance.id` are generated at runtime.

External readers can only consume a process context; publishing one requires cooperation from code running inside the instrumented process, such as an OpenTelemetry SDK.

A publisher can make the context available before any reader is running, and readers can access it without requiring the publishing process to be actively emitting telemetry.

For design rationale, alternatives and prototypes, see [OTEP 4719][otep].

## Process Context Format

The Process Context consists of a fixed header and a payload encoded using [Protocol Buffers][protobuf]. The payload contains the process Resource and additional attributes for external readers.

### Header

The header is stored at offset 0 of the memory mapping using native byte order with no additional padding, following this format:

| Field                       | Type      | Description                                                                                               |
|-----------------------------|-----------|-----------------------------------------------------------------------------------------------------------|
| `signature`                 | `char[8]` | Always set to the 8-byte sequence `"OTEL_CTX"` (not NUL-terminated; readers MUST compare exactly 8 bytes) |
| `version`                   | `uint32`  | Format version. Currently `2` (`1` might be used for development and can be ignored by readers)           |
| `payload_size`              | `uint32`  | Number of bytes of the encoded payload                                                                    |
| `monotonic_published_at_ns` | `uint64`  | Monotonic clock timestamp from `CLOCK_BOOTTIME` of when the context was published, in nanoseconds         |
| `payload`                   | `uint64`  | Pointer to payload (in the publishing process' address space), in protobuf format, cast to uint64         |

The `payload` MAY be placed after the header (with the `payload` pointer field correctly pointing at it) or elsewhere in the process memory.

Publishers SHOULD populate `monotonic_published_at_ns` with a timestamp from the `CLOCK_BOOTTIME` system clock.
This timestamp detects whether the context remains consistent while updates occur:

* A zero `monotonic_published_at_ns` value indicates the context is being mutated and is not yet ready for reading.
* Publishers MUST write a different `monotonic_published_at_ns` value on every update.

### Payload

The payload uses protobuf with the [`ProcessContext` message][process-context-proto].

`ProcessContext` contains:

- `resource`, containing an attribute projection of the [Resource](../resource/README.md) describing this process. It does not carry a [Schema URL](../schemas/README.md#schema-url).

  Attribute keys MUST be unique.

  > [!NOTE]
  > Software receiving duplicated keys may behave unpredictably.
- `attributes`, containing additional attributes to share with external readers that are not part of the standard Resource.

Whenever applicable, publishers SHOULD populate attributes following the existing OpenTelemetry [semantic conventions][semantic-conventions].

## Publication Protocol

Publishers that support Process Context Sharing MUST follow these steps when publishing the context:

1. **Check for existing mapping**: If a previous context was published, follow the "[Updating Protocol](#updating-protocol)" instead.
2. **Allocate new memfd and size it**: Create a new memfd using `memfd_create("OTEL_CTX", MFD_CLOEXEC | MFD_ALLOW_SEALING | MFD_NOEXEC_SEAL)`, size it with `ftruncate`.

   If `memfd_create` fails with `MFD_NOEXEC_SEAL`, publishers SHOULD retry without this flag to support kernels that do not yet implement it.
3. **Allocate a new mmap from the memfd then close the memfd**: Set up an mmap using `mmap(..., PROT_READ | PROT_WRITE, MAP_PRIVATE, memfd, 0)`. This makes the memfd show up in `/proc/<pid>/maps`; afterwards the file descriptor SHOULD be closed.
4. **If memfd is not available (step 2)**: If system security restrictions disallow memfd, fall back to creating a new anonymous mapping using `mmap(..., PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)` and use that instead.
5. **Prevent fork inheritance**: Apply `madvise(..., MADV_DONTFORK)` to prevent child processes from inheriting stale data.
6. **Encode payload**: Serialize the payload message using protobuf (storing it either following the header OR in a separate memory allocation).
7. **Write header fields**: Populate `signature`, `version`, `payload_size`, `payload` but not yet `monotonic_published_at_ns`.
8. **Memory barrier**: Use language/compiler-specific techniques to ensure all previous writes complete before proceeding (`atomic_thread_fence(memory_order_seq_cst)` or equivalent).
9. **Write timestamp**: Write `monotonic_published_at_ns` last. This field is used to detect that the context is ready for use by the reader.

   Publishers MUST write `monotonic_published_at_ns` last to ensure readers never observe incomplete or invalid data. Once this field is non-zero (and thus all fields are also non-zero), the entire mapping is considered valid.
10. **Name mapping**: Use `prctl(PR_SET_VMA, PR_SET_VMA_ANON_NAME, ..., "OTEL_CTX")` to name the mapping.

    If `memfd_create` succeeded (steps 2 and 3), publishers MUST perform this step unconditionally, even when naming is expected to fail (e.g. on legacy kernels), to allow external readers to detect the mapping attempt. Publishers SHOULD ignore errors returned by the `prctl` call.

    If `memfd_create` failed (thus requiring falling back to step 4) and `prctl` fails to name the mapping, the process context will not be available, and the `mmap` from step 4 should be destroyed.

If attributes are updated during the process lifetime, publishers MUST follow the "[Updating Protocol](#updating-protocol)".

If any required step fails, other than naming or allocating a new memfd, publishers MUST treat publication as failed and the process context will not be available.

Publishers MUST NOT make more than one process context active for the same process.

Publishers MUST serialize publication, updates, and dropping of the process context (e.g. by using a lock, or by only performing these operations from a single thread).

When multiple resources exist, as described by [OTEP 4665][multiple-resources-otep], publishers SHOULD include the default SDK resource in the process context.

> [!NOTE]
> Future work may enable more granular attribution of work to specific resources. For example, [OTEP 4947][thread-context-otep] describes identifying which threads are working on what in a multi-tenant scenario.

Publishers MAY drop the context during SDK shutdown by unmapping it (`munmap`), or retain it until the process terminates and the operating system reclaims the process memory.

> [!NOTE]
> Naming the mapping is only available on Linux 5.17+ when the `CONFIG_ANON_VMA_NAME` feature on the kernel is enabled. Many Linux distributions such as Ubuntu and Arch enable it. The reading protocol works regardless of whether `CONFIG_ANON_VMA_NAME` is available.
>
> On legacy kernels and those without `CONFIG_ANON_VMA_NAME`, eBPF readers can hook `prctl` naming attempts to detect new mappings. See [otel-ebpf-profiler PR #1399](https://github.com/open-telemetry/opentelemetry-ebpf-profiler/pull/1399).

## Reading Protocol

External readers (such as the OpenTelemetry eBPF Profiler or OBI) MUST follow these steps to discover and read process context:

1. **Locate mapping**: Parse `/proc/<pid>/maps` and search for entries with name **starting with** `[anon_shmem:OTEL_CTX]`, `[anon:OTEL_CTX]` or `/memfd:OTEL_CTX`.

2. **Validate signature and version**:
   - Read the first 8 bytes of the header and verify they match `OTEL_CTX`.
   - Read the version field and verify it is supported (currently `2`).

   - If both of these checks succeed, the reader SHOULD consider the mapping established and MAY cache the mapping address for that process for subsequent process context reads.
   - If either check fails, skip this mapping.

3. **Verify the rest of the header**:
   - Verify that `monotonic_published_at_ns` is non-zero (zero indicates the context is currently being mutated).

   - If this fails, restart at 2 (the reader MAY skip signature and version validation after mapping is considered established).

4. **Memory barrier**: Ensure previous reads terminate before proceeding (`atomic_thread_fence(memory_order_seq_cst)` or equivalent).

5. **Read payload**: Read the `payload` and `payload_size` fields, then copy `payload_size` bytes from the address referenced by `payload` into reader-local memory. Readers SHOULD enforce an upper bound on `payload_size`.

6. **Memory barrier**: Ensure previous reads terminate before proceeding (`atomic_thread_fence(memory_order_seq_cst)` or equivalent).

7. **Re-verify header**: Read `monotonic_published_at_ns` again. If it has not changed, the reader treats the read of header + payload as consistent. Because cross-process read APIs such as `process_vm_readv` provide no atomicity guarantee, this comparison is best-effort.

   If `monotonic_published_at_ns` is different from the value read in step 3, restart at 2 (the reader MAY skip signature and version validation after mapping is considered established).

8. **Decode payload**: Deserialize the bytes as a Protocol Buffer payload message.

9. **Apply attributes**: Use the decoded resource attributes to enrich telemetry collected from this process.

   Each successful read MUST replace the previously applied process-context attributes in full rather than merging them with earlier payloads.

   Because `ProcessContext` does not carry a Schema URL, readers MUST treat the published `resource` as having an unknown Schema URL and merge its attributes by exact key match without failing due to schema mismatch. Readers are not expected to perform schema transformation on published attributes.

   If the reader detects its own value for an attribute that is also present in the published `resource` (e.g. `service.instance.id`), it SHOULD use the published value.

Readers SHOULD gracefully handle missing, incomplete, or invalid mappings, as well as processes that incorrectly publish more than one process context. If a process does not publish context or if decoding fails, readers SHOULD fall back to default resource detection mechanisms.
Readers SHOULD limit the number of times they restart the reading protocol, and treat the context as unavailable for that read once the limit is reached.

Readers SHOULD use APIs such as `process_vm_readv` or equivalent to handle issues inherent to racy cross-process memory access gracefully. If a read operation for the header or payload returns fewer bytes than requested, readers MUST treat the read as failed and discard the snapshot.

After a successful read, an unchanged `monotonic_published_at_ns` value indicates that the payload remains consistent with that read. Readers MAY use `monotonic_published_at_ns` as a cache invalidation key. Readers that cache the mapping address or `monotonic_published_at_ns` MUST discard those cached values and return to step 1 if reading the cached header fails, if its signature or version is no longer valid, or if the reader observes a process image change (e.g. `execve`).

> [!NOTE]
> The different names in `/proc/<pid>/maps` result from the fallback options used to set up and name the mapping: `[anon_shmem:OTEL_CTX]` means both `memfd_create` and `prctl` succeeded; `[anon:OTEL_CTX]` means `memfd_create` failed but `prctl` succeeded; `/memfd:OTEL_CTX` means `memfd_create` succeeded but `prctl` failed. If both `memfd_create` and `prctl` fail, no valid context is established and the publisher treats publication as failed.

## Updating Protocol

When attributes change, publishers MUST follow these steps to update the process context mapping:

1. **Prepare new payload**: Serialize the new payload message.
2. **Signal update start**: Write `0` to the `monotonic_published_at_ns` field. This signals to readers that an update is in progress (readers verify this field is non-zero).
3. **Memory barrier**: Ensure the write to `monotonic_published_at_ns` is visible before proceeding (`atomic_thread_fence(memory_order_seq_cst)` or equivalent).
4. **Update payload fields**: Update the `payload` pointer and `payload_size` fields to point to the new payload.
5. **Memory barrier**: Ensure the payload fields are updated before finalizing the timestamp (`atomic_thread_fence(memory_order_seq_cst)` or equivalent).
6. **Signal update complete**: Write the new timestamp to `monotonic_published_at_ns`; this is an aligned 64-bit write and thus expected to be atomic.
   The new `monotonic_published_at_ns` MUST be different (and after) the value present before the update started.
7. **Name mapping**: Re-issue the `prctl(PR_SET_VMA, ...)` call to name the mapping. This step MUST be done unconditionally, although naming mappings is not always supported by the kernel.

> [!NOTE]
> Because readers check `monotonic_published_at_ns` before and after reading the payload, they detect concurrent updates and avoid inconsistent reads.

## SDK Configuration

SDKs MUST provide a way to enable and disable Process Context Sharing. While at Development status, it SHOULD default to disabled, whether configured using environment variables or [declarative configuration](../configuration/README.md#declarative-configuration). Where publication is unsupported (e.g. non-Linux), the SDK MUST treat it as a no-op.

| Name                                        | Description                                | Default | Type    |
|---------------------------------------------|--------------------------------------------|---------|---------|
| `OTEL_EXPERIMENTAL_PROCESS_CONTEXT_ENABLED` | Enable Process Context Sharing publication | `false` | Boolean |

By default, the published `resource` MUST be populated from the `Resource` produced by the SDK's [Resource Provider](../resource/sdk.md#resource-provider). SDKs SHOULD provide a way to override this resource.

## Interaction with Existing Functionality

This mechanism is additive and does not modify existing OpenTelemetry SDK behavior:

- Resource attributes continue to work as before for exporters within the process.
- The mapping is process-scoped and does not affect thread-local context propagation.

SDKs that do not implement this feature continue to function normally; external readers simply will not have access to their runtime-generated resource attributes.

[multiple-resources-otep]: ../../oteps/entities/4665-multiple-resource-in-sdk.md
[obi]: https://github.com/open-telemetry/opentelemetry-ebpf-instrumentation
[otep]: ../../oteps/profiles/4719-process-ctx.md
[process-context-proto]: https://github.com/open-telemetry/opentelemetry-proto/blob/main/opentelemetry/proto/processcontext/v1development/process_context.proto
[protobuf]: https://protobuf.dev/
[semantic-conventions]: https://opentelemetry.io/docs/specs/semconv/
[thread-context-otep]: ../../oteps/profiles/4947-thread-ctx.md
