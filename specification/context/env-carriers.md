# Environment Variables as Context Propagation Carriers

**Status**: [Stable](../document-status.md) except where otherwise specified

<details>
<summary>Table of Contents</summary>

<!-- START doctoc -->

- [Overview](#overview)
- [Propagator Mechanisms](#propagator-mechanisms)
  * [Key Name Normalization](#key-name-normalization)
  * [Operational Guidance](#operational-guidance)
    + [Environment Variable Immutability](#environment-variable-immutability)
    + [Process Spawning](#process-spawning)
    + [Security](#security)
- [Carrier Implementation Guidelines](#carrier-implementation-guidelines)
- [Process Instrumentation Guidelines](#process-instrumentation-guidelines)
  * [Incoming Context](#incoming-context)
  * [Child Process Injection](#child-process-injection)
  * [Configuration and Defaults](#configuration-and-defaults)
  * [Manual Propagation](#manual-propagation)

<!-- END doctoc -->

</details>

## Overview

Environment variables provide a mechanism to propagate context and baggage
information across process boundaries when network protocols are not
applicable. This specification extends the [API Propagators](../context/api-propagators.md)
to define how the
[TextMapPropagator](../context/api-propagators.md#textmap-propagator) can be
used with environment variables.

Common systems where context propagation via environment variables is useful
include:

- Batch processing systems
- CI/CD environments
- Command-line tools

## Propagator Mechanisms

Propagating context via environment variables involves reading and writing to
environment variables. A `TextMapPropagator` SHOULD be used alongside its
normal `Get`, `Set`, `Extract`, and `Inject` functionality as described in the [API
Propagators](api-propagators.md) specification.

When using environment variables as carriers:

- The **environment variable carrier** MUST be format-agnostic and MUST treat
  values as opaque strings and MUST NOT apply propagation-format-specific logic
  such as validating, parsing values, or enforcing other format-specific
  constraints.
- The **propagators** that implement specific propagation formats (for example,
  W3C Trace Context or W3C Baggage) remain solely responsible for:
  - choosing the key names they use with the carrier
  - enforcing naming conventions defined by those propagation formats
  - validating and parsing values
  - applying any truncation or other format-specific behaviors

Language implementations SHOULD document
[operational guidance](#operational-guidance), including initialization-time
extraction, child process environment handling, and security considerations.

Language implementations MUST NOT spawn child processes as part of environment
variable context propagation.

### Key Name Normalization

Language implementations MUST ensure that environment variable `Get`, `Set`,
and `Keys` operations use normalized key names for context propagation. To
normalize a key name, implementations MUST:

- replace an empty key name with a single underscore (`_`),
- uppercase ASCII letters,
- replace every character that is not an ASCII letter, digit, or underscore
  (`_`) with an underscore (`_`),
- prefix the name with an underscore (`_`) if it would otherwise start with an
  ASCII digit.

A normalized environment variable name is a non-empty environment variable name
that is unchanged by applying this normalization. Equivalently, a normalized
environment variable name matches the regular expression `^[A-Z_][A-Z0-9_]*$`.
An empty environment variable name is non-normalized and normalizes to `_`.

Environment variable names that do not match this pattern are non-normalized.

These requirements apply to whichever component implements the operation in a
language, such as a carrier, `Getter`, `Setter`, or other language-specific API:

- `Set` MUST write values using the normalized form of the key provided by the
  propagator.
- `Get` MUST normalize the key requested by the propagator and MUST use the
  normalized key name to read from the carrier.
- `Keys` MUST return only key names that are already normalized.

For example, if a propagator requests the key `x-b3-traceid`, the
environment-specific `Get` operation MUST normalize the requested key to
`X_B3_TRACEID` and read the `X_B3_TRACEID` environment variable. It MUST NOT
read a non-normalized environment variable named `x-b3-traceid`, even though
that name normalizes to `X_B3_TRACEID`.

> [!NOTE]
> On platforms with case-insensitive environment variable lookup, such as
> Windows, the platform lookup performed by `Get` may match an environment
> variable whose name differs from the normalized key only by case. For example,
> if a Windows process environment contains `traceparent`, reading the
> normalized key `TRACEPARENT` may return the value of `traceparent`.
>
> This normalization is consistent with the environment variable naming rules
> defined in [POSIX.1-2024](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/V1_chap08.html).

### Operational Guidance

> [!IMPORTANT]
> This section is non-normative and provides usage guidance only. It does not
> add requirements to the specification.

#### Environment Variable Immutability

Context-related environment variables are best treated as process-startup input:

- Applications typically read context-related environment variables during
  initialization.
- Applications avoid modifying context-related environment variables in the
  environment in which the parent process exists.

#### Process Spawning

When spawning child processes:

- A typical parent process flow copies the current environment variables (if
  applicable), modifies that copy, and injects context into the copy when
  spawning child processes.
- For a child process that handles a single invocation, startup is the typical
  point for extracting context from its environment.
- For multiple child processes with different contexts or baggage, separate
  environment variable copies keep the appropriate information isolated per
  child process.
- Application code remains responsible for receiving context from the SDK and
  passing it to the application's process spawning mechanism.

#### Security

Environment variables are generally accessible to all code running within a
process. On many systems, they can also be accessed by other processes or users
with appropriate permissions.

- Context propagation via environment variables is not appropriate for sensitive
  information.
- Multi-tenant environments have extra exposure risk when environment variables
  are visible to other processes or users with appropriate permissions.

<a id="implementation-guidelines"></a>

## Carrier Implementation Guidelines

> [!IMPORTANT]
> This section is non-normative and provides implementation guidance only. It
> does not add requirements to the specification.

Language implementations of OpenTelemetry have flexibility in how they expose
environment variable context propagation. The existing `TextMapPropagator` can
be used with environment-specific carriers, environment-specific
[`Getter`](api-propagators.md#getter-argument) and
[`Setter`](api-propagators.md#setter-argument) implementations, or carrier types
that implement these operations themselves. Whichever component performs `Get`,
`Set`, or `Keys` for environment variables is responsible for the normalization
behavior described above. Language-specific helper components are only expected
to operate on the carrier shapes supported by that language implementation.

Example implementations:

- [OpenTelemetry .NET implementation][di]
- [OpenTelemetry C++ implementation][ci]
- [OpenTelemetry Go implementation][gi]
- [OpenTelemetry Java implementation][ji]
- [OpenTelemetry JavaScript implementation][jsi]
- [OpenTelemetry Python implementation][pi]
- [OpenTelemetry Swift implementation][si]

## Process Instrumentation Guidelines

**Status**: [Development](../document-status.md)

> [!IMPORTANT]
> This section is non-normative and adds no specification requirements.

This section describes how agents, framework integrations, test runners, and
wrappers use [environment carriers](#carrier-implementation-guidelines) to
propagate context at invocation and child-process launch boundaries. Both
directions use configured [propagators](api-propagators.md#global-propagators)
and [key name normalization](#key-name-normalization).

### Incoming Context

When extraction is enabled, extract once from the environment supplied for the
invocation, after the instrumentation's propagators are configured. Pass a
`Context` without a `Span` to [`Extract`](api-propagators.md#extract) so that any
valid `SpanContext` in the result comes from the environment.

The instrumentation defines the invocation boundary and identifies which spans
it creates as entry points. An enclosing job span can be the sole entry span.
A test runner without an enclosing span can use each test attempt's top-level
span as an entry span.

For a command-line tool that runs in a fresh process for each invocation, the
invocation can span the process lifetime. Extract from the environment passed
to that process at launch. If a long-running build daemon receives an
environment with each build request, extract from the environment supplied
with that request.

Incoming context can be handled in three modes:

- **`parent`:** Use a valid extracted span context as the remote parent of each
  eligible entry span. An existing current span, a supplied parent, or an
  explicit application choice to create an independent root takes precedence.
- **`link`:** Add a link to the valid extracted span context on each eligible
  entry span, preserving its selected parent or root.
- **`none`:** Skip automatic extraction of trace context and baggage.

Supply the parent or link at [span creation](../trace/api.md#span-creation),
before sampling, preserving the extracted span context's remote status, trace
flags, and trace state. When using an extracted parent, the instrumentation
supplies it in the context with which it creates the entry span. Under the
[Trace API parent-selection rules](../trace/api.md#determining-the-parent-span-from-a-context),
a `Context` supplied to span creation without a `Span` produces a root span.

With [ParentBased](../trace/sdk.md#parentbased), the selected parent or root
determines which sampler is called in `link` mode. Samplers can also consider
links supplied at span creation.

Both `parent` and `link` use baggage accepted by their configured propagators.
When only baggage is available, add it to the invocation context and use the
span's normal parent and links. Application baggage values take
precedence on matching keys. Apply extracted baggage once at the invocation
boundary so that subsequent changes and removals follow normal inheritance.

Use the invocation context for work that belongs to the invocation, including
its asynchronous work. When activating an implicit context, restore the
previous context afterward.

### Child Process Injection

When child-process injection is enabled, use the environment the application
would pass to the child as the starting point. Apply changes to a copy to
preserve the parent environment and caller-owned launch settings.

If the application explicitly sets or removes any field of a propagation
format, preserve that format's fields and removals as supplied by the
application. Exclude the format from both injection and cleanup. If the
instrumentation can detect an explicit change but cannot isolate its format
within a composite propagator, skip that composite for the launch.

Use the environment as supplied by default in either of these cases:

- The launch API identifies a complete caller-supplied environment but cannot
  identify individual edits. For example, a non-nil Go `Cmd.Env` is a
  caller-supplied environment even when populated from the parent environment.
- The launch API exposes only the effective environment, with no way to tell
  which fields the caller set or removed.

An integration can offer a separate, explicit opt-in to injection in these
cases. With that opt-in, treat propagation fields of unknown origin as
inherited and continue to honor any detectable caller settings and removals.
Document that injection can replace caller-supplied values or add back fields
the caller removed.

Collect the output of the remaining propagators before editing the copy. If
the output is empty, use the environment the application would pass to the
child. Otherwise, clear inherited fields reported by those propagators through
[Fields](api-propagators.md#fields), including fields absent from the output,
then apply the output. Normalize the reported field names and match them using
the destination environment's lookup rules, including case-insensitive
matching on Windows. A composite that emits only baggage can therefore clear
inherited trace fields that are eligible for cleanup.

Child code can read inherited and injected fields directly from its
environment. Outgoing baggage can come from another carrier, such as an
HTTP request, even when incoming environment extraction is `none`. To prevent
propagation across a trust boundary, disable injection for those launches and
filter inherited propagation fields from the child environment.

Applications can also filter inherited fields outside the set reported by
the configured propagators. Supplying a complete filtered environment uses
the pass-through default described above.

### Configuration and Defaults

Instrumentation decides whether process context propagation is enabled by
default and how it relates to general trace instrumentation. Provide
independent controls for incoming extraction and child-process injection.

The recommended incoming mode is `none`, including when the instrumentation
can identify an invocation boundary. Select `parent` or `link` explicitly to
extract trace context and baggage with the configured propagators. Enabling
only child-process injection leaves incoming extraction disabled.

An inherited propagation field may describe an earlier or unrelated
invocation. Applying `parent` across a long-running process can attach
unrelated work to the launch trace long after the launching span ends. Valid
propagation fields carry no proof of origin and can affect trace correlation,
sampling decisions, and downstream baggage.

When process instrumentation is enabled, the recommended outgoing default is
to inject context on supported launches using the configured propagators,
subject to the [child environment precedence rules](#child-process-injection).
Inject the current trace context and live baggage when their respective
propagators are configured. A baggage propagator can emit baggage even when
there is no valid trace context.

Configuration belongs to the instrumentation and can vary by language and
technology. Document which spans and launches are covered, the defaults and
configuration controls, the precedence for application-supplied child
environments, and the behavior without a valid current span.

### Manual Propagation

Applications and instrumentation can implement propagation using the existing
propagator and Context APIs. The
[Go examples](https://pkg.go.dev/go.opentelemetry.io/contrib/propagators/envcar)
illustrate extraction at startup and injection into a child's environment.

[di]: https://github.com/open-telemetry/opentelemetry-dotnet/blob/main/src/OpenTelemetry.Api/Context/Propagation/EnvironmentVariableCarrier.cs
[ci]: https://github.com/open-telemetry/opentelemetry-cpp/blob/main/api/include/opentelemetry/context/propagation/environment_carrier.h
[gi]: https://github.com/open-telemetry/opentelemetry-go-contrib/tree/main/propagators/envcar
[ji]: https://github.com/open-telemetry/opentelemetry-java/tree/main/api/incubator/src/main/java/io/opentelemetry/api/incubator/propagation
[jsi]: https://github.com/open-telemetry/opentelemetry-js/tree/main/experimental/packages/opentelemetry-propagator-env-carrier
[pi]: https://github.com/open-telemetry/opentelemetry-python/blob/main/opentelemetry-api/src/opentelemetry/propagators/_envcarrier.py
[si]: https://github.com/open-telemetry/opentelemetry-swift-core/blob/main/Sources/OpenTelemetrySdk/Trace/Propagation/EnvironmentContextPropagator.swift
