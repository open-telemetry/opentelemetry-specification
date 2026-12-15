<!--- Hugo front matter used to generate the website version of this page:
linkTitle: TraceState
--->

# TraceState Handling

**Status**: [Development](../document-status.md)

<details>
<summary>Table of Contents</summary>

<!-- START doctoc -->

- [Key](#key)
- [Value](#value)
- [Setting values](#setting-values)
- [Predefined OpenTelemetry sub-keys](#predefined-opentelemetry-sub-keys)
  * [Sampling threshold value `th`](#sampling-threshold-value-th)
  * [Explicit randomness value `rv`](#explicit-randomness-value-rv)
  * [Zero adjusted count value `zc`](#zero-adjusted-count-value-zc)

<!-- END doctoc -->

</details>

In alignment to the [TraceContext](https://www.w3.org/TR/trace-context/) specification, this section uses the
Augmented Backus-Naur Form (ABNF) notation of [RFC5234](https://www.w3.org/TR/trace-context/#bib-rfc5234),
including the DIGIT rule in that document.

When setting [TraceState](api.md#tracestate) values that are part of the OTel ecosystem,
they MUST all be contained in a single entry using the `ot` key, with the value being
a semicolon separated list of key-value pairs such as:

* `ot=th:c;rv:6e6d1a75832a2f`
* `ot=foo:bar;k1:13`

The [TraceContext](https://www.w3.org/TR/trace-context/) specification defines support for multiple "tenants" each to use their own `tracestate` entry by prefixing `tenant@` to tenant-specific values in a mixed tracing environment. OpenTelemetry recognizes this syntax but does not specify an interpretation for multi-tenant `tracestate`.
The list can be formally defined as:

```
list        = list-member *( ";" list-member )
list-member = key ":" value
```

The complete list length MUST NOT exceed 256 characters, as defined by the
[TraceState value section](https://www.w3.org/TR/trace-context/#value),
and the used keys MUST be unique.

Instrumentation libraries and clients MUST NOT use this entry, and they MUST
instead use their own entry.

## Key

The key is an identifier that describes an OTel concern.
Simple examples are `th`, `rv`, or `k1`.

The key can be formally defined as:

```
key        = lcalpha *(lcalpha / DIGIT )
lcalpha    = %x61-7A ; a-z
```

Specific keys produced by OTel concerns MUST be defined as part of the Specification,
and hence it is forbidden to originate any key that has not been defined in
the Specification itself. When updating a valid `ot` entry, consumers MUST
preserve existing unrecognized syntactically valid key-value pairs (see
[Setting values](#setting-values)) for forward compatibility.

## Value

The value is an opaque string. Although it has no maximum allowed length,
it is recommended to use short values, as the **entire** list of key-values
MUST NOT exceed 256 characters.

The value can be formally defined as:

```
value      = *(chr)
chr        = ucalpha / lcalpha / DIGIT / "." / "_" / "-"
ucalpha    = %x41-5A ; A-Z
lcalpha    = %x61-7A ; a-z
```

## Setting values

Set values MUST be either updated or added to the `ot` entry in `TraceState`,
in order to preserve existing values belonging to other OTel concerns (including
unrecognized syntactically valid sub-keys defined by future versions of the
Specification). For example, if a given concern K wants to set `k1:13`:

* `ot=th:c;rv:6e6d1a75832a2f` will become `ot=th:c;rv:6e6d1a75832a2f;k1:13`.
* `ot=th:c;k1:7;rv:6e6d1a75832a2f` will become `ot=th:c;rv:6e6d1a75832a2f;k1:13`. Preserving the order is not required.

When removing a sub-key leaves the `ot` list empty, the `ot` entry MUST be
deleted from `TraceState`, because W3C TraceState does not allow empty values.

If setting a value ends up making the `ot` value exceed the 256 characters limit,
SDKs are advised to abort the operation and signal the user about the error, e.g.

```go
traceState, ok := SetTraceStateValue(traceState, value)
if ok {
  // Successfully set the specified value, traceState was updated.
} else {
  // traceState was not updated.
}
```

## Predefined OpenTelemetry sub-keys

The following values have been defined by OpenTelemetry.

### Sampling threshold value `th`

The OpenTelemetry TraceState `th` sub-key defines a sampling threshold, which conveys effective sampling probability.
Valid values of the `th` sub-key MUST consist of between 1 and 14 lowercase hexadecimal digits:

```
th-value = 1*14hexdigit
hexdigit = DIGIT / %x61-66 ; 0-9 or a-f
```

When encoding `th`, trailing zeros SHOULD be omitted, retaining a single `0` for threshold `0` since `th-value` MUST contain at least one digit.
To decode the threshold from the OpenTelemetry TraceState `th` value, first extend the value with trailing zeros to make 14 digits (accepting any valid 1 to 14 lowercase hexadecimal digits, including values with trailing zeros).
Then, parse the 14-digit value as a 56-bit unsigned hexadecimal number, yielding a rejection threshold in the range `[0, 2^56 - 1]`.

OpenTelemetry defines consistent sampling in terms of a 56-bit trace randomness value compared with the 56-bit rejection threshold.
When the randomness value is less than the rejection threshold, the span is not sampled.

The threshold value `0` indicates that no spans are being rejected, corresponding with 100% sampling.
For example, the following TraceState value identifies a trace with 100% sampling:

```
tracestate: ot=th:0
```

To calculate sampling probability from the rejection threshold, define a constant `MaxAdjustedCount` equal to 2^56, the number of distinct 56-bit values.
Because `Threshold` is in `[0, MaxAdjustedCount - 1]`, representable sampling probabilities are in `[2^-56, 1]` (a 0% sampling probability cannot be represented in `th`).
The sampling probability is defined:

```
Probability = (MaxAdjustedCount - Threshold) / MaxAdjustedCount
```

Threshold can be calculated from Probability:

```
Threshold = MaxAdjustedCount * (1 - Probability)
```

In sampling, the term _adjusted count_ refers to the effective number of items represented by a sampled item of telemetry.
The adjusted count of a span is the inverse of its sampling probability and can be derived from the threshold as follows.

```
AdjustedCount = MaxAdjustedCount / (MaxAdjustedCount - Threshold)
```

For example, here is a W3C TraceState value including an OpenTelemetry sampling threshold value:

```
tracestate: ot=th:c
```

This corresponds with 25% sampling probability, as follows:

- The hexadecimal value `c` is extended to `c0000000000000` for 56 bits
- The rejection threshold is `0xc0000000000000`, corresponding to a rejection probability of `0xc0000000000000 / 0x100000000000000`, which is 75%
- The sampling probability is 25%.

### Explicit randomness value `rv`

The OpenTelemetry TraceState `rv` sub-key defines an alternative source of randomness called the _explicit randomness value_.
Values of `rv` MUST be exactly 14 lowercase hexadecimal digits:

```
rv-value = 14hexdigit
```

The explicit randomness value is meant to be used instead of extracting randomness from TraceIDs, therefore it contains the same number of bits as W3C Trace Context Level 2 recommends for TraceIDs.

Lowercase hexadecimal digits are specified to enable direct lexicographical comparison between a sampling threshold and either the TraceID (as it appears in the `traceparent` header) or the explicit randomness value (as it appears in the `tracestate` header).

Explicit randomness values are meant to propagate through [`SpanContext`](api.md#spancontext) unmodified.
Explicit randomness values SHOULD NOT be erased from the OpenTelemetry TraceState or modified once associated with a new TraceID, so that sampling decisions made using the explicit randomness value are consistent across signals.

For example, here is a W3C TraceState value including an OpenTelemetry explicit randomness value:

```
tracestate: ot=rv:6e6d1a75832a2f
```

This corresponds with the explicit randomness value, an unsigned integer value, of 0x6e6d1a75832a2f. This randomness value is meant to be used instead of the least-significant 56 bits of the TraceID.
In this example, the 56-bit fraction (i.e., 0x6e6d1a75832a2f / 0x100000000000000 = 43.1%) supports making a consistent positive sampling decision at probabilities ranging from 56.9% through 100% (i.e., rejection threshold values 0x6e6d1a75832a2f through 0), the same as for a hexadecimal TraceID ending in 6e6d1a75832a2f without explicit randomness value.

### Zero adjusted count value `zc`

**Status**: [Development](../document-status.md)

The OpenTelemetry TraceState `zc` sub-key marks a span as having an
[adjusted count](./tracestate-probability-sampling.md#sampling-related-terms)
of zero. The span remains valid telemetry, but it contributes nothing to counts
estimated from sampled spans, such as metrics derived through
[span-to-metrics](./tracestate-probability-sampling.md#sampling-related-terms).

Spans can re-enter a telemetry pipeline after their counts have already been
accounted for, for example when spans are restored from an archive or replayed
from stored telemetry. Counting these spans again produces incorrect estimates:

- A span that was sampled the first time is counted twice.
- A span that was not sampled the first time is already represented by the
  adjusted count of the spans that were sampled.

The value of `zc` MUST be `1`. The sub-key carries a non-empty value so that
parsers that treat an empty value as absent do not drop it.

The `zc` sub-key is handled as follows:

- Components that re-introduce spans whose counts have already been accounted
  for, such as spans restored from an archive, SHOULD set `zc:1`.
- The `zc` sub-key applies to finished spans on the collection path.
  Components SHOULD NOT set `zc` in a [Context](../context/README.md) used to
  start new spans, because child spans would inherit it.
- The `zc` and `th` sub-keys MUST NOT both be present. A component that sets
  `zc` MUST erase `th`.
- A component that receives a span with both `zc` and `th` SHOULD erase `th`,
  consistent with erasing an
  [apparently inconsistent threshold](./tracestate-probability-sampling.md#general-requirements).
- A [sampling stage](./tracestate-probability-sampling.md#sampling-stages)
  that receives a span with `zc` MUST NOT add `th`. It MAY drop the span. It
  SHOULD NOT erase or modify `zc`.
- Components that estimate counts from sampled spans SHOULD treat a span with
  `zc` as having an adjusted count of zero, even if `th` is also present.

For example, here is a W3C TraceState value marking a span with an adjusted
count of zero:

```
tracestate: ot=zc:1
```

The `zc` sub-key can be combined with other sub-keys, such as an explicit
randomness value:

```
tracestate: ot=zc:1;rv:6e6d1a75832a2f
```
