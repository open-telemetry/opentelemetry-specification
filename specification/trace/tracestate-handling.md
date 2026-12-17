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
- [Parsing](#parsing)
- [Setting values](#setting-values)
- [Predefined OpenTelemetry sub-keys](#predefined-opentelemetry-sub-keys)
  * [Sampling threshold value `th`](#sampling-threshold-value-th)
  * [Explicit randomness value `rv`](#explicit-randomness-value-rv)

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
and the used keys MUST be unique (see [Parsing](#parsing) for handling
oversized, invalid, or duplicate entries).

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
the Specification itself. When updating an `ot` entry, consumers MUST
preserve existing unique, unrecognized syntactically valid key-value pairs (see
[Parsing](#parsing) and [Setting values](#setting-values)) for forward
compatibility.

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

## Parsing

If an incoming `ot` value exceeds 256 characters (violating the
[TraceState value section](https://www.w3.org/TR/trace-context/#value)),
consumers MUST discard the entire `ot` entry and treat all sub-keys as absent.

Otherwise, when parsing an incoming `ot` entry, consumers MUST split the value
on `;` and validate each member independently rather than rejecting the entire
`ot` entry when a single member is invalid:

* If a member does not conform to the `list-member` syntax (including empty
  members from leading, trailing, or consecutive `;` characters), consumers
  MUST discard that member and continue parsing the remaining members.
* Among remaining members conforming to `list-member`, if a `key` appears more
  than once in the `ot` value (regardless of whether each occurrence conforms
  to any predefined sub-key value syntax), consumers MUST discard all
  occurrences of that key and treat it as absent.
* If a unique member uses a predefined OpenTelemetry sub-key (such as `th` or
  `rv`) whose value does not conform to that sub-key's syntax, consumers MUST
  discard that member and treat the sub-key as absent.
* Unrecognized sub-keys that are unique and conform to the `list-member` syntax
  MUST be preserved when updating the `ot` entry (see
  [Setting values](#setting-values)).

## Setting values

Set values MUST be either updated or added to the `ot` entry in `TraceState`,
in order to preserve existing values belonging to other OTel concerns (including
unique, unrecognized syntactically valid sub-keys defined by future versions of
the Specification). For example, if a given concern K wants to set `k1:13`:

* `ot=th:c;rv:6e6d1a75832a2f` will become `ot=th:c;rv:6e6d1a75832a2f;k1:13`.
* `ot=th:c;k1:7;rv:6e6d1a75832a2f` will become `ot=th:c;rv:6e6d1a75832a2f;k1:13`. Preserving the order is not required.

When updating and serializing an `ot` entry, consumers MUST omit any members
discarded during [parsing](#parsing) (oversized incoming entries, malformed
members, duplicate sub-keys, and predefined sub-keys with invalid values) so
that the outgoing `ot` value conforms to the `list` syntax, 256-character
limit, and key uniqueness requirement.

When updating an `ot` entry (including removing a sub-key or omitting discarded
members) leaves the `ot` list empty, the `ot` entry MUST be deleted from
`TraceState`, because W3C TraceState does not allow empty values.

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
