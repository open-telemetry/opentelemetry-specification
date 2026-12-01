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
- Child-process startup is the point where context is extracted from
  environment variables.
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
invocation, after the instrumentation's propagators are configured. A command
can use its launch environment. A long-running build daemon uses the
environment supplied with the current build invocation.

The instrumentation defines the invocation boundary and identifies which spans
it creates as entry points. For example, an enclosing job span can be the
sole entry span. A test runner without an enclosing span can use each test
attempt's top-level span as an entry span. A short-lived, single-purpose
command can use the process lifetime as the scope of its one invocation.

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

When child-process injection is enabled, copy the environment the application
would pass to the child. Inject the selected current propagation context into
the copy, preserving the parent environment and caller-owned launch settings.

Explicit application settings for child propagation fields, including
removals, take precedence. Keep the application's fields for a propagation
format together so injected values cannot be paired with application-supplied
values from a different context. If a launch API exposes a complete
caller-supplied environment and lacks the information to identify explicit
changes to individual fields, use that environment as supplied by default.
For example, Go treats a non-nil `Cmd.Env` as a supplied environment regardless
of how the caller populated the slice. For launch APIs that only expose the
effective environment, document what can be detected and how to disable
injection for manually prepared environments.

Child code can read inherited and injected fields directly from its
environment. Outgoing baggage can originate in another carrier, such as an
HTTP request, even when incoming environment extraction is `none`. To prevent
propagation across a trust boundary, disable injection for those launches and
filter inherited propagation fields from the child environment.

When injection emits no propagation fields for a launch, use the environment
the application would pass to the child.

When the selected outgoing propagators emit one or more fields, clear the
inherited fields they report through [Fields](api-propagators.md#fields) before
applying the output. A combined propagator can therefore clear inherited trace
fields when it emits only baggage.
Normalize the field names and match them using the destination environment's
lookup rules, including case-insensitive matching on Windows. Clearing the
listed fields removes inherited values even when the propagator omits those
fields from the replacement.

Applications can supply a filtered child environment to remove inherited
propagation fields outside the set reported by those propagators.

### Configuration and Defaults

Enable automatic process context propagation explicitly, independently of
general trace instrumentation. Provide independent controls for incoming
extraction and child-process injection.

For integrations explicitly enabled for process propagation, `parent` is the
recommended incoming mode when the instrumentation can identify the
invocation, the environment supplied for it, and its entry spans. Use `none`
when the instrumentation cannot establish that boundary, for example when
an agent only has a shared startup environment. At a defined invocation
boundary, an explicitly configured incoming mode takes precedence over the
default. Outgoing-only configuration leaves incoming extraction disabled.

An inherited propagation field may describe an earlier or unrelated
invocation. Both `parent` and `link` accept context from the invocation's
environment. Valid propagation fields carry no proof of origin and can affect
trace correlation, sampling decisions, and downstream baggage.

The recommended outgoing default is trace context injection for supported
launches covered by the opt-in. Sending live baggage to child processes is a
separate explicit choice. An integration can select propagators for outbound
process propagation. If it can only inject a combined trace context and
baggage propagator, enable that combination for child launches explicitly.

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
