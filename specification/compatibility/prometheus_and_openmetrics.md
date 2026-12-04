<!--- Hugo front matter used to generate the website version of this page:
linkTitle: Prometheus and OpenMetrics
aliases:
  - /docs/reference/specification/compatibility/openmetrics
  - /docs/specs/otel/compatibility/openmetrics
--->

# Prometheus and OpenMetrics Compatibility

**Status**: [Mixed](../document-status.md)

<details>
<summary>Table of Contents</summary>

<!-- START doctoc -->

- [Differences between Prometheus formats](#differences-between-prometheus-formats)
- [Prometheus Metric points to OTLP](#prometheus-metric-points-to-otlp)
  * [Metric Metadata](#metric-metadata)
  * [Timestamps](#timestamps)
  * [Counters](#counters)
  * [Gauges](#gauges)
  * [Info](#info)
  * [StateSet](#stateset)
  * [Unknown-typed](#unknown-typed)
  * [Histograms](#histograms)
  * [Native Histograms](#native-histograms)
  * [Summaries](#summaries)
  * [Dropped Types](#dropped-types)
  * [Exemplars](#exemplars)
  * [Instrumentation Scope](#instrumentation-scope)
  * [Metric Labels](#metric-labels)
  * [Resource Attributes](#resource-attributes)
    + [Scraping metrics (pull)](#scraping-metrics-pull)
    + [Remote Write metrics (push)](#remote-write-metrics-push)
    + [Entity-Aware Prometheus-to-OTLP Translation](#entity-aware-prometheus-to-otlp-translation)
- [OTLP Metric points to Prometheus](#otlp-metric-points-to-prometheus)
  * [Metric Metadata](#metric-metadata-1)
  * [Instrumentation Scope](#instrumentation-scope-1)
  * [Gauges](#gauges-1)
  * [Sums](#sums)
  * [Histograms](#histograms-1)
    + [Histograms as Prometheus Histograms](#histograms-as-prometheus-histograms)
    + [Histograms as Prometheus NHCB](#histograms-as-prometheus-nhcb)
  * [Exponential Histograms](#exponential-histograms)
  * [Summaries](#summaries-1)
  * [Metric Attributes](#metric-attributes)
  * [Exemplar Conversion](#exemplar-conversion)
  * [Resource Attributes](#resource-attributes-1)
    + [Single-Resource Pull Exporters](#single-resource-pull-exporters)
    + [Multi-Resource Translators](#multi-resource-translators)

<!-- END doctoc -->

</details>

## Differences between Prometheus formats

This document covers OpenTelemetry compatibility with various Prometheus-related formats, including:

Formats used for Scraping metrics (pull):

* [Prometheus text exposition format](https://github.com/prometheus/docs/blob/main/docs/instrumenting/exposition_formats.md)
* [Prometheus protobuf format](https://github.com/prometheus/client_model/blob/01ca24cafc7877ed5ce091083068cde086b7c3dc/io/prometheus/client/metrics.proto)
* [OpenMetrics text format](https://github.com/prometheus/OpenMetrics/blob/1386544931307dff279688f332890c31b6c5de36/specification/OpenMetrics.md#text-format)
* (Not yet supported by Prometheus) [OpenMetrics protobuf format](https://github.com/prometheus/OpenMetrics/blob/1386544931307dff279688f332890c31b6c5de36/specification/OpenMetrics.md#protobuf-format)

Formats used for Pushing metrics:

* [Prometheus Remote Write format](https://github.com/prometheus/prometheus/blob/main/prompb/remote.proto)

The document below uses "Prometheus" to refer to the union of all of these
formats, even though support for particular features may be missing from the
specific format. To avoid duplicating the specification for each format, this
document will include requirements which may not be feasible to implement in
all Prometheus formats. The following features are not consistently supported
at the time of writing:

* Exemplars are not currently supported in the Prometheus text exposition format.
  * Exemplars MUST be dropped if they are not supported.
* Info and StateSet-typed metrics are not currently supported by the Prometheus text exposition format or Prometheus protobuf format.
  * If the specification below requires producing a Prometheus Info-typed metric, a Prometheus Gauge with an additional `_info` name suffix MUST be produced if Info-typed metrics are not supported.
  * If the specification below requires producing a Prometheus StateSet-typed metric, a Prometheus Gauge MUST be produced instead if StateSet-typed metrics are not supported.
* Exponential (Native) Histograms are not currently supported in the Prometheus text exposition format or the OpenMetrics text or proto formats.
  * Exponential (Native) Histograms SHOULD be dropped if they are not supported, or MAY be converted to fixed-bucket histograms.

## Prometheus Metric points to OTLP

**Status**: [Development](../document-status.md)

### Metric Metadata

**Status**: [Stable](../document-status.md)

The [Prometheus Metric Name](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information)
MUST be added as the Name of the OTLP metric. The name SHOULD NOT be altered.

[Prometheus UNIT metadata](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#metricfamily),
if present, MUST be converted to the unit of the OTLP metric. The unit MUST
be translated from words to the UCUM abbreviation if it is in the following set
of commonly-used units:

| Prometheus Unit | UCUM Abbreviation |
| :--- | :--- |
| `days` | `d` |
| `hours` | `h` |
| `minutes` | `min` |
| `seconds` | `s` |
| `milliseconds` | `ms` |
| `microseconds` | `us` |
| `nanoseconds` | `ns` |
| `bytes` | `By` |
| `kibibytes` | `KiBy` |
| `mebibytes` | `MiBy` |
| `gibibytes` | `GiBy` |
| `tebibytes` | `TiBy` |
| `kilobytes` | `kBy` |
| `megabytes` | `MBy` |
| `gigabytes` | `GBy` |
| `terabytes` | `TBy` |
| `meters` | `m` |
| `volts` | `V` |
| `amperes` | `A` |
| `joules` | `J` |
| `watts` | `W` |
| `grams` | `g` |
| `celsius` | `Cel` |
| `hertz` | `Hz` |
| `percent` | `%` |

[Prometheus HELP metadata](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information),
if present, MUST be added as the description of the OTLP metric.

[Prometheus TYPE metadata](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information),
if present, MUST be used to determine the OTLP data type, and dictates
type-specific conversion rules listed below. Metric families without type
metadata follow rules for [unknown-typed](#unknown-typed) metrics below.
The TYPE metadata MUST also be added to the OTLP [metric.metadata][metricMetadata]
under the `prometheus.type` key (e.g. `prometheus.type="unknown"`).

### Timestamps

**Status**: [Stable](../document-status.md)

If present, the Prometheus Metric Sample's Start timestamp (also referred to as the Created timestamp) MUST be converted to the Start timestamp of the OTLP data point. If no start timestamp is present, the start time of the OTLP data point SHOULD be left unset.

If present, the Prometheus Metric Sample's Timestamp MUST be converted to the Timestamp of the OTLP data point. For metrics scraped from a Prometheus endpoint without an explicit timestamp, the timestamp of the OTLP data point MUST be set to the time of the scrape.

### Counters

**Status**: [Stable](../document-status.md)

A [Prometheus Counter](https://prometheus.io/docs/instrumenting/exposition_formats/#basic-info) MUST be converted to an OTLP Sum with `is_monotonic` equal to `true`.

Exemplars on the Prometheus Counter Sample MUST be converted to OpenTelemetry
Exemplars on the OpenTelemetry Sum data point following the rules in
[Exemplars](#exemplars).

### Gauges

**Status**: [Stable](../document-status.md)

A [Prometheus Gauge](https://prometheus.io/docs/instrumenting/exposition_formats/#basic-info) MUST be converted to an OTLP Gauge.

### Info

**Status**: [Stable](../document-status.md)

A [Prometheus Info](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#info) metric MUST be converted to an OTLP Non-Monotonic Sum unless it is the `target` info metric, which is used to populate [resource attributes](#resource-attributes). A Prometheus Info metric can be thought of as a special-case of the Prometheus Gauge metric which has a value of 1, and whose labels generally stays constant over the life of the process. It is converted to a OTLP Non-Monotonic Sum, rather than an OTLP Gauge, because the value of 1 is intended to be viewed as a count, which should be summed together when aggregating away labels.

### StateSet

**Status**: [Development](../document-status.md)

A [Prometheus StateSet](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#stateset) metric MUST be converted to an OTLP Non-Monotonic Sum. A Prometheus StateSet metric can be thought of as a special-case of the Prometheus Gauge which has a 0 or 1 value, and has one metric point for every possible state. It is converted to an OTLP Non-Monotonic Sum, rather than an OTLP Gauge, because the value of 1 is intended to be viewed as a count, which should be summed together when aggregating away labels.

### Unknown-typed

**Status**: [Stable](../document-status.md)

A [Prometheus Unknown](https://prometheus.io/docs/instrumenting/exposition_formats/#basic-info) MUST be converted to an OTLP Gauge.

### Histograms

**Status**: [Stable](../document-status.md)

A [Prometheus Histogram](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#histogram) MUST be converted to an [OTLP Histogram](https://opentelemetry.io/docs/specs/otel/metrics/data-model/#histogram).

Prometheus bucket boundaries become OTLP explicit bounds, except the +Inf boundary which is dropped. The sample values associated with the Prometheus bucket boundaries become OTLP bucket counts, including the value associated with the +Inf boundary. The Prometheus Histogram Count becomes the OTLP Histogram Count and Prometheus Histogram Sum becomes OTLP Histogram Sum.

In the text format, Prometheus histograms buckets, count and sum are sent as separate samples and they MUST be merged together when forming an OTLP Histogram. Samples with a `_bucket` suffix will have an `le` label denoting the bucket boundary, whose value is the total count of observations less than the bucket boundary. The count of the OpenTelemetry bucket is computed as the difference between the bucket and the next-lowest bucket, if it exists. Lines with `_count` and `_sum` suffixes are used to determine the histogram's count and sum.

* If `_count` is not present, the metric MUST be dropped.
* If `_sum` is not present, the histogram's sum MUST be unset.

Exemplars on the Prometheus Histogram Sample MUST be converted to OpenTelemetry
Exemplars on the OpenTelemetry Histogram data point following the rules in
[Exemplars](#exemplars).

### Native Histograms

**Status**: [Stable](../document-status.md)

A [Prometheus Native Histogram](https://prometheus.io/docs/specs/native_histograms/)
with standard (exponential) schema (i.e. schemas -4 to 8) and which are
of the integer and counter [flavor](https://prometheus.io/docs/specs/native_histograms/#flavors)
MUST be converted to an OTLP Exponential Histogram as follows:

- If the Native Histogram `ResetHint` (or `CounterResetHint`) indicates gauge
  type, the native histogram is dropped. Otherwise this field is ignored.
- `Schema` is converted to the Exponential Histogram `Scale`.
- The `NoRecordedValue` flag is set to `true` if the `Sum` is equal to the
  [Stale NaN value](https://github.com/prometheus/prometheus/blob/main/model/value/value.go).
  Otherwise,
  - `Count` is made equal to the sum of all valid bucket counts by adding up
    - the `ZeroCount`,
    - the bucket counts from the sparse bucket layout described below, except
      for overflow buckets.
  - `Sum` is converted to the Exponential Histogram `Sum`. Note that the `Sum`
    may be `NaN` in case the Native Histogram observed the value `NaN` or both
    `-Inf` and `+Inf`. The `Sum` may also be `-Inf` or `+Inf`.
- `Timestamp` is converted to the Exponential Histogram `TimeUnixNano` after
  converting milliseconds to nanoseconds.
- `ZeroCount` is converted directly to the Exponential Histogram `ZeroCount`.
- `ZeroThreshold`, is converted to the Exponential Histogram `ZeroThreshold`.
- The [sparse bucket layout](https://prometheus.io/docs/specs/native_histograms/#buckets)
  represented by `PositiveSpans` and `PositiveDeltas` is converted to the
  Exponential Histogram dense layout represented by `Positive` bucket counts and
  `Offset`.

  - The `PositiveDeltas` are delta encoded bucket counts, where the first value
    is an absolute bucket count and each subsequent value is a delta to the
    previous value.
  - The Exponential Histogram `Positive` `Offset` is set to the first
    `PositiveSpan`'s `Offset` minus 1 (`PositiveSpans[0].Offset-1`) if there
    are spans, otherwise left at 0. The minus one is because Prometheus Native
    histogram buckets are indexed by their upper boundary while Exponential
    Histograms are indexed by their lower boundary.
  - The `PositiveSpans` encode the index into the `Positive` bucket counts for
    each value in the `PositiveDeltas`. The index starts from 0 for the first
    span, for subsequent spans the span's `Offset` is added to the previous
    index. The span's `Length` indicates the number of continuous indexes to
    use.
  - The Native Histogram may contain overflow buckets. If converted to
    an Exponential Histogram bucket, the overflow bucket would map to values
    outside the IEEE float range. Overflow buckets MUST be dropped and not
    counted in the overall `Count`.

- The `NegativeSpans` and `NegativeDeltas` are converted the same way as the
  positive buckets.
- `Min` and `Max` are not set.
- `StartTimeUnixNano` is set to the `Start Timestamp` timestamp, if available.
- `AggregationTemporality` is set to `cumulative`.

A Native histogram with custom buckets (NHCB) schema (i.e. schema -53) and which
are of the integer and counter [flavor](https://prometheus.io/docs/specs/native_histograms/#flavors)
MUST be converted to an OTLP Histogram as follows:

- If the Native Histogram `ResetHint` (or `CounterResetHint`) indicates gauge
  type, the native histogram is dropped. Otherwise this field is ignored.
- The `NoRecordedValue` flag is set to `true` if the `Sum` is equal to the
  [Stale NaN value](https://github.com/prometheus/prometheus/blob/main/model/value/value.go).
  Otherwise,
  - `Count` is converted to Histogram `Count`. Note that the `Count`
    is equal to the sum of all bucket counts.
  - `Sum` is converted to the Histogram `Sum`. Note that the `Sum`
    may be `NaN` in case the Native Histogram observed the value `NaN` or both
    `-Inf` and `+Inf`. The `Sum` may also be `-Inf` or `+Inf`.
- `Timestamp` is converted to the Histogram `TimeUnixNano` after
  converting milliseconds to nanoseconds.
- `Min` and `Max` are not set.
- [`CustomValues`](https://prometheus.io/docs/specs/native_histograms/#custom-values)
  is converted to bucket boundaries. The `+Inf` bucket is implicit, therefore
  `N` `CustomValues` represent `N+1` Histogram bucket counts.
- The [sparse bucket layout](https://prometheus.io/docs/specs/native_histograms/#buckets)
  represented by `PositiveSpans` and `PositiveDeltas` is converted to
  Histogram bucket counts.

  - The `PositiveDeltas` are delta encoded bucket counts, where the first value
    is an absolute bucket count and each subsequent value is a delta to the
    previous value.
  - The `PositiveSpans` encode the index into the bucket counts for each value
    in the `PositiveDeltas`. The index starts from the `Offset` in the first
    span and for subsequent spans the span's `Offset` is added to the previous
    index. The span's `Length` indicates the number of continuous indexes to
    use.

- `StartTimeUnixNano` is set to the `Start Timestamp`, if available.
- `AggregationTemporality` is set to `cumulative`.

Native histograms of the float or gauge flavors MUST be dropped.

Native Histograms with `Schema` outside of the range [-4, 8] and not equal to
-53 MUST be dropped.

Exemplars on the Prometheus Native Histogram Sample MUST be converted to
OpenTelemetry Exemplars on the OpenTelemetry Exponential Histogram data point
following the rules in [Exemplars](#exemplars).

### Summaries

**Status**: [Stable](../document-status.md)

[Prometheus Summary](https://prometheus.io/docs/instrumenting/exposition_formats/#basic-info) MUST be converted to an [OTLP Summary](https://opentelemetry.io/docs/specs/otel/metrics/data-model/#summary-legacy).

Prometheus Summary Quantiles become OTLP Summary Quantiles. Prometheus Summary Count becomes OTLP Summary Count and Prometheus Summary Sum becomes OTLP Summary Sum.

In the text format, samples without suffixes have the `quantile` label to identify the quantile points of the Prometheus Summary. Extra samples with the same metric name but with the suffixes `_count` and `_sum` are used to identify the Prometheus Summary Count and Sum respectively.

In text formats where Prometheus Summaries are represented by multiple samples, samples with same [metric family](https://github.com/prometheus/OpenMetrics/blob/main/specification/OpenMetrics.md#metricfamily) name MUST be merged together into a single OTLP Summary.

* If `_count` is not present, the metric MUST be dropped.
* If `_sum` is not present, the summary's sum MUST be [set to zero.](https://github.com/open-telemetry/opentelemetry-proto/blob/d8729d40f629dba12694b44c4c32c1eab109b00a/opentelemetry/proto/metrics/v1/metrics.proto#L601)

### Dropped Types

**Status**: [Stable](../document-status.md)

The following Prometheus types MUST be dropped:

* [Prometheus GaugeHistogram](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#gaugehistogram)
* [Prometheus Native GaugeHistogram](https://prometheus.io/docs/specs/native_histograms/#gauge-histograms-vs-counter-histograms)

### Exemplars

**Status**: [Stable](../document-status.md)

[Prometheus Exemplars](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#exemplars)
MUST be converted to OpenTelemetry Exemplars as follows:

* If present, the timestamp MUST be used as the OpenTelemetry exemplar's
  timestamp.
* If present, and if the values are valid Trace and Span IDs, the `trace_id` and
  `span_id` labels MUST be converted to the OpenTelemetry Exemplar's Trace ID and
  Span ID, respectively.
* All labels other than `trace_id` and `span_id` MUST be added to the OpenTelemetry
  exemplar as filtered attributes.

### Instrumentation Scope

**Status**: [Stable](../document-status.md)

Labels with `otel_scope_` prefix MUST be dropped from all metric points
and used as the Instrumentation Scope name (`otel_scope_name`),
version (`otel_scope_version`), schema URL (`otel_scope_schema_url`),
attributes (`otel_scope_[attribute]`).

```
# TYPE http_server_duration counter
http_server_duration{otel_scope_name="go.opentelemetry.io.contrib.instrumentation.net.http.otelhttp",otel_scope_schema_url="https://opentelemetry.io/schemas/1.31.0",otel_scope_version="v0.24.0",otel_scope_library_mascot="gopher"...} 1
```

becomes:

```yaml
# within a resource_metrics
scope_metrics:
  scope:
    name: go.opentelemetry.io.contrib.instrumentation.net.http.otelhttp
    version: v0.24.0
    attributes:
      library_mascot: gopher
  schema_url: https://opentelemetry.io/schemas/1.31.0 
  metrics:
  - name: http_server_duration
    data:
      sum:
        data_points:
        - value: 1
```

Metrics which do not have any label with `otel_scope_` prefix
MUST be assigned an instrumentation scope identifying the entity performing
the translation from Prometheus to OpenTelemetry (e.g. the collector's
Prometheus receiver).

### Metric Labels

**Status**: [Development](../document-status.md)

Labels of metrics MUST be copied to data point attributes, except for the
following labels, which MUST NOT be copied:

- `__name__`,
- `job` and `instance`,
- labels with empty values,
- the `le` label of classic Prometheus histogram buckets,
- the `quantile` label of Prometheus summaries,
- labels with the `otel_scope_` prefix, which are handled according to the
  [Instrumentation Scope](#instrumentation-scope) rules.

Labels of the `target` info metric are implicitly excluded, as `target` info
metric samples are not turned into data points.

### Resource Attributes

**Status**: [Development](../document-status.md)

In Prometheus metrics, the `job` and `instance` labels are used as join keys
between metrics and the `target` info metric. Therefore, a new Resource MUST be
created for each `job` and `instance` pair encountered in the metric labels,
except for the `target` info metric, which supplies correlated Resource
attributes.

Translators SHOULD provide a configuration option, referred to below as pair
storage, to store the `job` and `instance` labels of each Resource as the
`prometheus.job` and `prometheus.instance` Resource attributes. Pair storage
MUST be disabled by default. `prometheus.job` and `prometheus.instance` are
working names pending registration in OpenTelemetry Semantic Conventions.

When pair storage is enabled and both `job` and `instance` are non-empty,
translators MUST store both attributes once on the Resource and MUST NOT add
them as data point attributes. The stored values are the final `job` and
`instance` labels, as defined for [scraping](#scraping-metrics-pull) and
[Remote Write](#remote-write-metrics-push) below. If either label is empty,
translators MUST NOT store either attribute.

Storing the pair keeps scrape coordinates separate from OpenTelemetry service
identity. It lets OTLP-to-Prometheus translators
[use the pair as `job` and `instance`](#multi-resource-translators) for
Resources without `service.*` attributes, so that `service.*` derivation can
be disabled.

Ordinary metric labels named `service.name`, `service.namespace`,
`service.instance.id`, `prometheus.job`, or `prometheus.instance` remain data
point attributes and MUST NOT populate Resource attributes.

In addition to the attributes described below, the
[`target`](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#supporting-target-metadata-in-both-push-based-and-pull-based-systems)
info metric supplies Resource attributes. If present, the `target` info metric
MUST be dropped from the batch of metrics, and its labels MUST be processed for
each `(job, instance)` pair within the same scrape or Remote Write request in
the following order:

1. **Select and validate `target` info series:** A `target` info series is
   the OpenMetrics `target` Info metric family or a scalar series named exactly
   `target_info`; distinct names such as `target_info_total` remain ordinary
   metrics. Translators MUST use the newest sample of each `target` info series
   in the scrape or Remote Write request. A series is valid when its type is
   Info, Gauge, unknown, or unset, and its newest sample is either a stale
   marker or has the value `1`. If several samples share the newest timestamp,
   the series is valid only when they are all stale markers or all have the
   value `1`. A valid series is active unless its newest sample is a stale
   marker, and only active series contribute Resource attributes. Invalid
   series, such as Histogram or Counter types or a value other than `1`, MUST
   NOT contribute Resource attributes and SHOULD be reported as a warning per
   [error handling guidelines](../error-handling.md); valid sibling series
   still apply.
2. **Decode reversible escaping only with pair storage:** By default, label
   keys and values of the `target` info metric MUST NOT be altered. In
   particular, translators MUST NOT reinterpret the bare labels
   `service_name`, `service_namespace`, and `service_instance_id` as
   `service.name`, `service.namespace`, and `service.instance.id`; they remain
   Resource attributes under their literal keys.

   When pair storage is enabled, translators MUST decode the `target` info keys
   that encode `service.name`, `service.namespace`, `service.instance.id`,
   `prometheus.job`, and `prometheus.instance` if the scrape negotiated a
   reversible
   [Prometheus escaping scheme](https://prometheus.io/docs/instrumenting/escaping_schemes/)
   (`dots` or `values`), or if the Remote Write receiver is configured with
   one. For example, `service_dot_name` (`dots`) and `U__service_2e_name`
   (`values`) both decode to `service.name`. Other keys, such as
   `service__name`, stay unchanged. Remote Write receivers decode nothing by
   default, and configuring an escaping scheme on a Remote Write receiver while
   pair storage is disabled MUST be rejected as invalid configuration.

   If several labels on one `target` info series decode to the same key, equal
   values collapse into one attribute. If the values differ, translators MUST
   omit the attribute and SHOULD report a warning.
3. **Exclude identity and provenance labels:** Translators MUST exclude `job`,
   `instance`, and `__name__` when converting `target` info labels to Resource
   attributes. When pair storage is enabled, translators MUST also exclude
   `prometheus.job` and `prometheus.instance` (after step 2), so `target` info
   metadata cannot overwrite the stored scrape coordinates.
4. **Merge active contributors by agreement:** Associate active `target` info
   series with ordinary metrics by exact `(job, instance)` pair equality. When
   several active `target` info series share a pair, translators MUST retain
   an attribute only when all of them agree on its presence and value;
   conflicting attributes MUST be omitted and SHOULD be reported per
   [error handling guidelines](../error-handling.md). For Remote Write, the
   contributors for a pair are the active series in the current request or,
   if the request has none for that pair, the
   [cached contributors](#remote-write-metrics-push).
5. **Determine declared service attributes:** Only non-empty string values for
   `service.name`, `service.namespace`, or `service.instance.id` surviving
   step 4 count as present; empty values are treated as absent.

Accepted labels from the `target` info metric take precedence over all derived
Resource attributes below.

Translators MUST preserve any `service.name`, `service.namespace`, and
`service.instance.id` attributes present after step 5. Unless derivation is
disabled, translators MUST set a missing `service.name` to the value of `job`
and a missing `service.instance.id` to the value of `instance`, skipping a
label that is the empty string. This applies to each attribute separately, so
a target that declares only `service.name` still gets `service.instance.id`
from `instance`.

Translators that support pair storage MUST provide a configuration option to
disable this derivation, which then leaves missing `service.*` attributes
unset. The option MUST be disabled by default. The option applies only to
Resources that have a stored pair. Where the pair is not stored, such as a
Remote Write pair with one empty label, translators MUST still derive from the
non-empty label. Enabling the option while pair storage is disabled MUST be
rejected as invalid configuration.

#### Scraping metrics (pull)

**Status**: [Development](../document-status.md)

When scraping a Prometheus endpoint, Resource attributes MUST be added to the
scraped metrics to distinguish them from metrics from other Prometheus
endpoints.

The `job` and `instance` labels are attached by Prometheus to each scraped
metric as described in
[Jobs and instances](https://prometheus.io/docs/concepts/jobs_instances/).
If the `job` or `instance` label of a metric is missing or empty, for example
due to `metric_relabel_configs`, the missing label MUST be set to the
corresponding label of the scrape target, after
[relabeling](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#relabel_config).
If either label is still missing or empty, the scrape MUST fail.

The following attributes SHOULD be associated with scraped metrics as Resource
attributes, and MUST NOT be added as metric attributes:

| OTLP Resource Attribute | Description |
| ----------------------- | ----------- |
| `server.address` | The `<host>` portion of the `__address__` label of the scrape target after relabeling, unless it is localhost, a loopback address, or an unspecified address |
| `server.port` | The `<port>` portion of the `__address__` label of the scrape target after relabeling, if present |
| `url.scheme` | `http` or `https` from the `__scheme__` label of the scrape target after relabeling |

Further attributes (such as from K8s service discovery metadata labels) MAY be
added to the Resource attributes.

#### Remote Write metrics (push)

**Status**: [Development](../document-status.md)

When receiving metrics over Prometheus Remote Write, a missing `job` or
`instance` label MUST be treated as the empty string. Metrics MUST be grouped
into one Resource per distinct `(job, instance)` pair, including pairs where
one or both values are the empty string.

A `target` info metric can arrive in a different request than the metrics it
describes. Receivers MAY therefore apply accepted Resource attributes from a
`target` info metric received in an earlier request to metrics with the same
`(job, instance)` pair in later requests (for example by caching them), and a
request containing only `target` info MAY update that cached state. When
caching across requests:

- Active `target` info series in the current request MUST take precedence
  over cached contributors for the metrics in that request.
- The cached contributors for a `(job, instance)` pair MUST be replaced by the
  current request's active series for that pair only when the request's newest
  active sample for the pair is not older than the newest cached sample for
  the pair. Stale markers do not count toward this comparison.
- A newer [stale](https://github.com/prometheus/prometheus/blob/main/model/value/value.go)
  sample for a `target` info label set MUST retire that cached contributor.
- Older samples MUST NOT resurrect retired or replaced state.
- If a cached entry is evicted or reset, receivers MUST NOT serve a partial
  attribute subset for that `(job, instance)` pair.

#### Entity-Aware Prometheus-to-OTLP Translation

**Status**: [Development](../document-status.md)

Under the [Resource Data Model](../resource/data-model.md#identity) and
[Entity Data Model](../entities/data-model.md), Resource attributes not
associated with any entity remain identifying, including `prometheus.job` and
`prometheus.instance` on entity-less Resources and uninterpreted `service_*`
attributes.

When a translator emits `EntityRef` entries:

- When a target declares `service.name`, `service.namespace`, or
  `service.instance.id` on `target` info, translators SHOULD emit the matching
  [service entities](https://opentelemetry.io/docs/specs/semconv/registry/entities/service/):
  `service` with `id_keys: [service.name]`, `service.instance` with
  `id_keys: [service.instance.id]`, and `service.namespace` with
  `id_keys: [service.namespace]`.
- When `prometheus.job` and `prometheus.instance` are stored, translators
  SHOULD reference them through the `description_keys` of the most specific of
  these entities only, per
  [Placement of Shared Descriptive Attributes](../entities/data-model.md#placement-of-shared-descriptive-attributes).
- Default-derived `service.name` and `service.instance.id` values MUST NOT
  cause `EntityRef` emission.

<!-- TODO: together with entity-based `job` and `instance` synthesis for
multi-resource translators, define an optional scrape-target entity (working
name `prometheus.scrape_target`, with `prometheus.job` and
`prometheus.instance` in `id_keys`) for targets that declare no service
attributes. Also define a mechanism to relay source-authored `EntityRef`
entries through Prometheus exposition without adding a scrape-target entity
beside a relayed application entity or repairing invalid entries. -->

## OTLP Metric points to Prometheus

### Metric Metadata

**Status**: [Stable](../document-status.md)

Prometheus Pull exporters for OpenTelemetry metric data MUST NOT allow duplicate
UNIT, HELP, or TYPE comments for the same metric name to be returned in a single
scrape of the Prometheus endpoint. Exporters MUST drop entire metrics to prevent
conflicting TYPE comments, but SHOULD NOT drop metric points as a result of
conflicting UNIT or HELP comments. Instead, all but one of the conflicting UNIT
and HELP comments (but not metric points) SHOULD be dropped. If dropping a
comment or metric points, the exporter SHOULD warn the user through error
logging. Note that SDKs are required to [warn the user over duplicate instrument
registration, indicative of the same problem](https://opentelemetry.io/docs/specs/otel/metrics/sdk/#duplicate-instrument-registration).

The Name of an OTLP metric MUST be added as the
[Prometheus Metric Name](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information).
Prometheus naming conventions encourage metric names to match the regular
expression: `[a-zA-Z_:]([a-zA-Z0-9_:])*`. Discouraged characters in the metric
name SHOULD be replaced with the `_` character by default, aiming for
compatibility with Prometheus conventions. Multiple consecutive `_` characters
SHOULD be replaced with a single `_` character.

The Unit of an OTLP metric point MUST be converted from the UCUM unit to the
equivalent unit word in Prometheus if it is included in the
table in [Metric Metadata above](#metric-metadata).

Portions of the Unit within brackets (e.g. {packet}) MUST be dropped.

Units defined as rates over time (e.g. "m/s") MUST be converted to words (e.g.
"meters_per_second").

The resulting unit SHOULD be added to the metric as
[UNIT metadata](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#metricfamily).
A suffix to the metric name SHOULD be added unless the metric name already ends with the
unit (before type-specific suffixes). The
unit suffix comes before any type-specific suffixes.

The description of an OTLP metrics point MUST be added as
[HELP metadata](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information).

The data point type of an OTLP metric MUST be added as
[TYPE metadata](https://prometheus.io/docs/instrumenting/exposition_formats/#comments-help-text-and-type-information).
It also dictates type-specific conversion rules listed below.

### Instrumentation Scope

**Status**: [Stable](../document-status.md)

Prometheus exporters MUST by default add
the scope name as the `otel_scope_name` label,
the scope version as the `otel_scope_version` label,
the scope schema URL as the `otel_scope_schema_url` label,
the scope attributes as labels with `otel_scope_` prefix and following the rules
described in the [`Metric Attributes`](#metric-attributes) section below,
on all metric points, based on the scope the original data point was nested in.
Scope attributes that, after adding the `otel_scope_` prefix and applying the
label-name conversion described in [`Metric Attributes`](#metric-attributes),
would conflict with `otel_scope_name`, `otel_scope_version`, or
`otel_scope_schema_url` MUST be dropped.

### Gauges

**Status**: [Stable](../document-status.md)

An [OpenTelemetry Gauge](../metrics/data-model.md#gauge) MUST be converted following 
a hint present in [metric.metadata][metricMetadata]:
- If the `prometheus.type` key is absent, or its value is equal to `gauge`, the datapoint MUST be transformed to a Prometheus Gauge.
- If the `prometheus.type` key has value equal to `unkown`, the datapoint MUST be transformed to a Prometheus Unknown.
- If the `prometheus.type` key has value equal to `info`, the datapoint SHOULD be transformed to a Prometheus Info.
- If the `prometheus.type` key has value equal to `stateset`, the datapoint SHOULD be transformed to a Prometheus Stateset.

Exemplars on OpenTelemetry Gauges SHOULD be dropped.

### Sums

**Status**: [Stable](../document-status.md)

An [OpenTelemetry Sum](../metrics/data-model.md#sums) MUST be converted following the rules below:

- If the aggregation temporality is cumulative and the sum is monotonic, it MUST be converted to a Prometheus Counter.
- If the aggregation temporality is cumulative and the sum is non-monotonic, it should follow the same rules as described for [OpenTelemetry Gauge](#gauges-1)
- If the aggregation temporality is delta and the sum is monotonic, it MAY be converted to a cumulative temporality and become a Prometheus Counter. The following behaviors are expected:
  - The new data point type must be the same as the accumulated data point type.
  - The new data point's start time must match the time of the accumulated data point. If not, see [detecting alignment issues](../metrics/data-model.md#sums-detecting-alignment-issues).

If the metric name for monotonic Sum metric points does not end in a suffix of `_total` a suffix of `_total` SHOULD be added by default, otherwise the name MUST remain unchanged.

Monotonic Sum metric points with `StartTimeUnixNano` SHOULD transform `StartTimeUnixNano` into Prometheus `StartTime`, following the appropriate format used by each Prometheus protocol. 

If Sum is converted to a Prometheus Counter, then `Exemplars` MUST be converted
as described in the [Exemplar Conversion](#exemplar-conversion) section.
Otherwise, `Exemplars` SHOULD be dropped. If the Prometheus protocol only
supports a single exemplar on the Counter sample, the latest exemplar SHOULD be
converted. This matches the behavior of Prometheus client libraries, which is to keep the
latest exemplar for counter instruments.

### Histograms

**Status**: [Stable](../document-status.md), except where otherwise specified.

An [OpenTelemetry Histogram](../metrics/data-model.md#histogram) with a cumulative aggregation temporality MUST be converted to a Prometheus Histogram by default.

[Development](../document-status.md): Users may opt-in to converting an OpenTelemetry Histogram to a [Prometheus Native Histogram with Custom Buckets](#histograms-as-prometheus-nhcb) (NHCB) instead when allowed by the Prometheus Protocol.

OpenTelemetry Histograms with Delta aggregation temporality MAY be aggregated into a Cumulative aggregation temporality and follow the logic below, or MUST be dropped.

#### Histograms as Prometheus Histograms

**Status**: [Stable](../document-status.md)

When converting to a Prometheus Histogram, an OpenTelemetry Histogram MUST
be converted following the rules below:

- `Count` is converted to the Histogram `Count`.
- `Sum`, if set, is converted to the Histogram `Sum`. The sum is positive and monotonic
  when all observations in the histogram are positive or zero. When the `Sum` is
  not set and the output protocol requires the existence of `Sum`, then the data
  point MUST be dropped, otherwise the `Sum` MUST be omitted.
- The bucket boundaries in `ExplicitBounds` plus the implicit `+Inf` boundary
  and the `BucketCounts` are converted to Histogram `Buckets` in ascending order
  of the `ExplicitBounds` value. For each bucket the explicit bound is
  converted to the upper bound and the sum of all bucket counts up to
  and including the current bucket is converted to the cumulative count.
- If set, `StartTimeUnixNano` SHOULD be transformed into Prometheus `StartTime`,
  following the appropriate format used by each Prometheus protocol.
- `Min` and `Max` are not used.
- `Exemplars` are converted as described in the
  [Exemplar Conversion](#exemplar-conversion) section. If the Prometheus
  protocol only supports a single exemplar per-bucket, the latest
  exemplar that falls into each bucket SHOULD be converted.

#### Histograms as Prometheus NHCB

**Status**: [Development](../document-status.md)

NHCB output is currently only supported by the [Prometheus Remote-Write 2.0
or later](https://prometheus.io/docs/specs/prw/remote_write_spec_2_0/) protocol.

When converting to a Prometheus NHCB, only a single NHCB metric MUST be created:

- The [flavor](https://prometheus.io/docs/specs/native_histograms/#flavors)
  of the NHCB MUST be integer counter.
- The `ResetHint` in the NHCB MUST be set to `UNKNOWN`. OpenTelemetry does not
  carry an explicit reset flag, so `UNKNOWN` lets Prometheus auto-detect resets
  from the values and avoids any semantic divergence with OpenTelemetry's reset
  model.
- The `Schema` in the NHCB MUST be set to -53.
- `TimeUnixNano` is converted to the Prometheus `Timestamp` after
  converting nanoseconds to milliseconds.
- If set, `StartTimeUnixNano` SHOULD be transformed into Prometheus `StartTime`,
  following the appropriate format used by each Prometheus protocol.
- The bucket boundaries in `ExplicitBounds` are written into the NHCB
  `CustomValues` in ascending order. The implicit `+Inf` upper bound MUST NOT be
  written into `CustomValues`; it is represented by the overflow bucket at index
  `len(CustomValues)`.
- All fields of the NHCB that are not explicitly referenced here MUST be set to
  their zero value, such as zero threshold, zero count, negative spans, negative
  deltas, etc.
- `Min` and `Max` are not used.
- `Exemplars` are converted into the Native Histogram's flat `Exemplars` list,
  as described in the [Exemplar Conversion](#exemplar-conversion) section.
- If the `NoRecordedValue` flag is set to `true`, the NHCB MUST be marked as
  [stale](https://prometheus.io/docs/specs/native_histograms/#staleness-markers):
  - The Native Histogram `Sum` MUST be set to the Stale NaN value.
  - The Native Histogram `Count` MUST be set to zero. `PositiveSpans` and
    `PositiveDeltas` MUST be left empty.
- If the `NoRecordedValue` flag is set to `false`:
  - `Count` is converted to Native Histogram `Count`.
  - `Sum`, if set, is converted to the Native Histogram `Sum`; otherwise, the
    metric point MUST be dropped.
  - The dense `BucketCounts` are converted into the
    [sparse bucket layout](https://prometheus.io/docs/specs/native_histograms/#buckets)
    in `PositiveSpans` and `PositiveDeltas` (even for buckets with negative
    boundaries).
    - Non-zero bucket counts MUST be converted into `PositiveDeltas`. Zero-count
      buckets MAY also be included in `PositiveDeltas` to extend an enclosing
      span (rather than creating a gap between spans) and reduce the number of
      `PositiveSpans`.
    - Bucket counts that need to be converted are converted into
      `PositiveDeltas`, which is delta encoded. The first converted value is
      written as is, the rest as delta to the previous converted value. Unlike
      the conversion to
      [Prometheus Histograms](#histograms-as-prometheus-histograms), no
      cumulative summation across buckets is required — OpenTelemetry and
      Native Histogram bucket counts are already per-bucket.
    - The `PositiveSpans` encode the index into the `CustomValues` for each
      value in the `PositiveDeltas`. The first span's `Offset` is the index of
      the upper bound of the first converted bucket (zero-based into
      `CustomValues`). For subsequent spans, `Offset` is the number of buckets
      that were not converted between the end of the previous span and the start
      of this one. `Length` is the number of consecutive converted buckets in
      the span.
    - For example: if the bucket boundaries are `-2, -1, 0, 1, 2, +Inf` and
      bucket counts are `10, 0, 0, 20, 5, 2`, then the `CustomValues` will be
      `-2, -1, 0, 1, 2`. If only the non-zero bucket counts `10, 20, 5, 2` are
      converted, then the `PositiveSpans` will be
      `{Offset: 0, Length: 1}, {Offset: 2, Length: 3}` and `PositiveDeltas`
      will be `10, 10, -15, -3`.

### Exponential Histograms

**Status**: [Stable](../document-status.md)

An [OpenTelemetry Exponential Histogram](../metrics/data-model.md#exponentialhistogram)
with a cumulative aggregation temporality MUST be converted to a Prometheus
Native Histogram with standard (exponential) schema as follows:

- The [flavor](https://prometheus.io/docs/specs/native_histograms/#flavors)
  of the Native Histogram MUST be of the integer and counter flavor.
- The `ResetHint` (or `CounterResetHint`) in the Native Histogram MUST be set
  to `UNKNOWN`. OpenTelemetry does not carry an explicit reset flag, so
  `UNKNOWN` lets Prometheus auto-detect resets from the values and avoids any
  semantic divergence with OpenTelemetry's reset model.
- `Scale` is converted to the Native Histogram `Schema`. Valid values for
  `Schema` are in the range [-4, 8]. If `Scale` is > 8 then Exponential
  Histogram data points SHOULD be downscaled to a scale accepted by Prometheus.
  If `Scale` is < -4, the data point MUST be dropped. Any data point unable to
  be rescaled to an acceptable range MUST be dropped.
- `TimeUnixNano` is converted to the Native Histogram `Timestamp` after
  converting nanoseconds to milliseconds.
- If set, `StartTimeUnixNano` SHOULD be transformed into Prometheus `StartTime`,
  following the appropriate format used by each Prometheus protocol.
- `ZeroThreshold`, if set, is converted to the Native Histogram `ZeroThreshold`.
  Otherwise, it is set to zero.
- All fields of the Native Histogram that are not explicitly referenced here
  MUST be set to their zero value, such as custom values.
- `Min` and `Max` are not used.
- `Exemplars` are converted into the Native Histogram's flat `Exemplars` list,
  as described in the [Exemplar Conversion](#exemplar-conversion) section.
- If the `NoRecordedValue` flag is set to `true`, the Native Histogram MUST be
  marked as
  [stale](https://prometheus.io/docs/specs/native_histograms/#staleness-markers):
  - The Native Histogram `Sum` MUST be set to the Stale NaN value.
  - The Native Histogram `Count` MUST be set to zero. `ZeroCount`,
    `PositiveSpans`, `PositiveDeltas`, `NegativeSpans`, and `NegativeDeltas`
    MUST be left empty.
- If the `NoRecordedValue` flag is set to `false`:
  - `Count` is converted to the Native Histogram `Count`.
  - `Sum`, if set, is converted to the Native Histogram `Sum`; otherwise, the
    metric point MUST be dropped.
  - `ZeroCount` is converted directly to the Native Histogram `ZeroCount`.
  - The dense bucket layout represented by `Positive` bucket counts and
    `Offset` is converted into the Native Histogram
    [sparse bucket layout](https://prometheus.io/docs/specs/native_histograms/#buckets)
    in `PositiveSpans` and `PositiveDeltas`. The same conversion is applied
    separately to `Negative` bucket counts and `Offset`, producing
    `NegativeSpans` and `NegativeDeltas`. Note that Prometheus Native
    Histogram buckets are indexed by their upper boundary while Exponential
    Histogram buckets are indexed by their lower boundary, so the Native
    Histogram bucket index of the Exponential Histogram bucket at array
    position `i` (zero-based) is `Offset + i + 1`.
    - Non-zero bucket counts MUST be converted into `PositiveDeltas` (or
      `NegativeDeltas`). Zero-count buckets MAY also be included to extend
      an enclosing span (rather than creating a gap between spans) and
      reduce the number of `PositiveSpans` (or `NegativeSpans`).
    - Bucket counts that need to be converted are converted into
      `PositiveDeltas` (or `NegativeDeltas`), which is delta encoded. The
      first converted value is written as is, the rest as delta to the
      previous converted value. No cumulative summation across buckets is
      required — OpenTelemetry and Native Histogram bucket counts are
      already per-bucket.
    - `PositiveSpans` (or `NegativeSpans`) encode where the converted
      buckets sit in the Native Histogram bucket index. The first span's
      `Offset` is the Native Histogram bucket index of the first converted
      bucket. For subsequent spans, `Offset` is the number of buckets that
      were not converted between the end of the previous span and the
      start of this one. `Length` is the number of consecutive converted
      buckets in the span.
    - For example: if `Positive.Offset` is `3` and `Positive.BucketCounts`
      is `10, 0, 0, 20, 5, 2`, those buckets sit at Native Histogram bucket
      indexes `4, 5, 6, 7, 8, 9`. If only the non-zero bucket counts
      `10, 20, 5, 2` are converted, then `PositiveSpans` will be
      `{Offset: 4, Length: 1}, {Offset: 2, Length: 3}` and `PositiveDeltas`
      will be `10, 10, -15, -3`.

[OpenTelemetry Exponential Histograms](../metrics/data-model.md#exponentialhistogram)
with a delta aggregation temporality MAY be aggregated into a cumulative
aggregation temporality and follow the logic above, or MUST be dropped.

### Summaries

**Status**: [Stable](../document-status.md)

An [OpenTelemetry Summary](../metrics/data-model.md#summary-legacy) MUST be
converted to a Prometheus Summary as follows:

- Attributes are converted as described in the
  [`Metric Attributes`](#metric-attributes) section.
- The count is converted to the Summary's count.
- The sum is converted to the Summary's sum.
- Quantiles are converted to the Summary's quantiles. The `quantile` label
  value MUST be the stringified floating point value of each quantile (between
  0.0 and 1.0), starting from lowest to highest, and all being non-negative.
  The value of each quantile is the computed value of the quantile point.
- When using a push protocol, such as Prometheus Remote Write,
  `time_unix_nano` is converted to the Summary's timestamp. Explicit timestamps
  SHOULD NOT be used for pull protocols, such as the Prometheus text exposition
  format, where Prometheus assigns the scrape timestamp.
- The `start_time_unix_nano` is converted to the Summary's start timestamp, if
  supported.

Exemplars on OpenTelemetry Summaries SHOULD be dropped.

### Metric Attributes

**Status**: [Stable](../document-status.md)

OpenTelemetry Metric Attributes MUST be converted to
[Prometheus labels](https://prometheus.io/docs/concepts/data_model/#metric-names-and-labels).
String Attribute values are converted directly to Metric Attributes, and
non-string Attribute values MUST be converted to string attributes following
the [attribute specification](../common/README.md#anyvalue-representation-for-non-otlp-protocols). Prometheus
naming conventions encourage metric names to match the following regular expression:
`[a-zA-Z_]([a-zA-Z0-9_])*`. Discouraged characters SHOULD be replaced with the
`_` character. Multiple consecutive `_` characters SHOULD be replaced with a
single `_` character. This conversion, or other labels (e.g. `otel_scope_name`)
added by this specification, may cause different OpenTelemetry keys to map to
the same Prometheus key. In such cases, the values MUST be concatenated together,
separated by `;`, and ordered by the lexicographical order of the original keys.
Non-empty `job` and `instance` labels that this specification adds to identify
the Resource (see [Resource Attributes](#resource-attributes-1)) are an
exception: they MUST take precedence over colliding attributes, and colliding
values MUST NOT be concatenated into them. An empty `job` or `instance` is not
added and therefore does not collide.

### Exemplar Conversion

**Status**: [Stable](../document-status.md)

When an exemplar is converted per the metric-type-specific sections above,
the [OpenTelemetry Exemplar](../metrics/data-model.md#exemplars) MUST be converted
to a Prometheus exemplar if the Prometheus (push or pull) protocol being used
supports them, as follows:

* If present, the OpenTelemetry Exemplar's Trace ID and Span ID MUST be added as
  Exemplar labels using the `trace_id` and `span_id` keys, respectively. These
  labels MUST take precedence over labels from `filtered_attributes` in cases
  where there is a key collision.
* Timestamps MUST be added as timestamps on the Prometheus exemplar.
* `filtered_attributes` MUST be added as labels on the Prometheus exemplar,
  unless they would exceed the Prometheus protocol's exemplar limits. For
  example, OpenMetrics 1.0 imposes a
  [128 character limit](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#exemplars).

### Resource Attributes

**Status**: [Development](../document-status.md)

In Prometheus exporters and OTLP-to-Prometheus translators, all OpenTelemetry
Resource attributes SHOULD be converted to a
[`target` info metric](https://github.com/prometheus/OpenMetrics/blob/v1.0.0/specification/OpenMetrics.md#supporting-target-metadata-in-both-push-based-and-pull-based-systems)
if the Resource is not [empty](../resource/sdk.md#the-empty-resource), or MUST
be dropped. Resource attributes MAY be copied to labels of exported metric
families if required by configuration, or MUST be dropped by default.

The `target` info metric MUST be an info-typed metric family. If info-typed
metric families are not yet supported by the Prometheus client library or
protocol, a gauge-typed metric family named `target_info` with a constant
value of `1` MUST be used instead.

To convert OTLP Resource attributes to Prometheus labels on `target` info,
string attribute values are converted directly to labels, and non-string
attribute values MUST be converted to string values following
[AnyValue representation for non-OTLP protocols](../common/README.md#anyvalue-representation-for-non-otlp-protocols).
Label-name conversion and key collisions on `target` info follow
[`Metric Attributes`](#metric-attributes) (concatenating colliding values with
`;` in lexicographical order of original keys), including its exception for
the `job` and `instance` labels.

#### Single-Resource Pull Exporters

**Status**: [Development](../document-status.md)

In single-resource Prometheus pull exporters (such as an OpenTelemetry SDK
Prometheus exporter), there MUST be at most one `target` info metric exposed.
Its labels MUST include the converted Resource attributes and MUST NOT include
any other labels (no `job` or `instance` labels are synthesized by the
exporter).

#### Multi-Resource Translators

**Status**: [Development](../document-status.md)

In multi-resource translators — including aggregated pull exporters (such as
the OpenTelemetry Collector's Prometheus exporter exposing a
["federated"](https://prometheus.io/docs/prometheus/latest/federation/)
endpoint),
[Prometheus Remote Write](https://prometheus.io/docs/specs/prw/remote_write_spec_2_0/)
exporters, and Prometheus OTLP ingestion endpoints — metrics from multiple
Resources are emitted together and require disambiguation. Because classic
Prometheus exposition and Remote Write formats have no native Resource
dimension, [`job` and `instance`](https://prometheus.io/docs/concepts/jobs_instances/)
labels distinguish targets and serve as the join key between ordinary metrics
and `target` info.

Multi-resource translators MUST select `job` and `instance` for each Resource
in the following order:

1. **`EntityRef` entries present:** Translators SHOULD report invalid
   entries, such as an entry with an empty type, no `id_keys`, or a referenced
   key that is missing from the Resource, per
   [error handling guidelines](../error-handling.md). Until this specification
   defines how to synthesize `job` and `instance` from entities, translators
   MUST select `job` and `instance` by rules 2 to 4 as if the Resource had no
   `EntityRef` entries.
   <!-- TODO: define synthesis of `job` and `instance` from complete Resource
   identity: each entity's type and `id_keys` attributes, plus every Resource
   attribute that no `EntityRef` references; attributes referenced only
   through `description_keys` are excluded. Settle the UUIDv5 namespace, a
   canonical typed serialization, Entity Schema URL handling, contextual
   identity, the `job` rule, and how the change is gated. Once synthesis is
   defined, Resources with `EntityRef` entries are not expected to use the
   verbatim `prometheus.job` and `prometheus.instance` fallback. -->
2. **Entity-less Resource with any valid `service.name`, `service.namespace`,
   or `service.instance.id`:** In OpenTelemetry Semantic Conventions, the
   `service.name`, `service.namespace`, and `service.instance.id` triplet is
   [required to be unique](https://github.com/open-telemetry/semantic-conventions/blob/main/docs/resource/README.md#service).
   When at least one of these three attributes is present as a non-empty
   string:
   - If `service.name` is a non-empty string, `job` MUST be set to
     `<service.namespace>/<service.name>` when `service.namespace` is a
     non-empty string, or `<service.name>` otherwise. If `service.name` is
     absent or empty (including when only `service.namespace` is set), `job`
     SHOULD be set to the empty string.
   - If `service.instance.id` is a non-empty string, `instance` MUST be set to
     `service.instance.id`; otherwise `instance` SHOULD be set to the empty
     string.
   - Translators MUST NOT fill a missing `job` or `instance` from
     `prometheus.job` or `prometheus.instance`.
   - Any `prometheus.job` and `prometheus.instance` Resource attributes remain
     ordinary `target` info labels.
   - Non-string values for `service.name`, `service.namespace`, or
     `service.instance.id` MUST NOT be treated as valid declarations for
     `job`/`instance` selection; translators MUST retain them as stringified
     ordinary `target` info labels and SHOULD report a warning.
3. **Entity-less Resource with no valid `service.*` declaration and both
   `prometheus.job` and `prometheus.instance` present as non-empty strings:**
   Translators MUST use `prometheus.job` verbatim as `job` and
   `prometheus.instance` verbatim as `instance` on every produced Prometheus
   metric and on `target` info. The consumed `prometheus.job` and
   `prometheus.instance` attributes MUST NOT also be emitted as additional
   metadata labels on `target` info.
4. **Entity-less Resource with no valid `service.*` declaration and absent,
   incomplete, empty, or non-string `prometheus.job`/`prometheus.instance`:**
   Translators SHOULD set `job` and `instance` to the empty string, retain any
   unusable `prometheus.job` or `prometheus.instance` attributes as stringified
   ordinary `target` info labels, and SHOULD report a warning when a partial or
   non-string pair was supplied.

Data point attributes named `prometheus.job` or `prometheus.instance` MUST be
translated as ordinary metric labels and MUST NOT participate in Resource
fallback. Explicitly promoted `prometheus.job` or `prometheus.instance`
Resource attributes are emitted under their translated label names without
altering `job` and `instance` selection.

The selected `job` and `instance` labels MUST be added to every Prometheus
metric produced from the Resource, including the `target` info metric, unless
they are empty. The `target` info metric labels MUST include the converted
Resource attributes (excluding `prometheus.job` and `prometheus.instance` when
consumed by rule 3) and MUST NOT include any other labels except `job` and
`instance`. If no metadata labels other than `job` and `instance` would remain
on `target` info (for example, an undeclared target carrying only
`prometheus.job` and `prometheus.instance`), translators MAY omit the `target`
info metric.

An empty selected `job` or `instance` is equivalent to an absent label, so it
neither collides with nor overrides other attributes. A non-empty selected
`job` or `instance` MUST be identical on ordinary metrics and on `target` info.
Per the exception in [`Metric Attributes`](#metric-attributes), it takes
precedence over colliding attributes. On `target` info, colliding Resource
attributes MUST be omitted and SHOULD be reported as a warning.

There MUST be at most one `target` info metric exported for each unique
combination of `job` and `instance`. When multiple fallback Resources under
rule 3 share the same `(job, instance)` pair, translators MUST retain other
Resource attributes on `target` info only when all contributing Resources agree
on presence and value, omitting conflicting attributes with a warning.

> [!NOTE]
> _Non-normative compatibility and rollout guidance:_
>
> - **Collision under underscore escaping:** When default `service.*`
>   derivation is enabled on a receiver alongside underscore-escaped output and
>   retention of all Resource attributes on `target` info, derived
>   `service.name` / `service.instance.id` and uninterpreted `service_name` /
>   `service_instance_id` labels both translate to `service_name` /
>   `service_instance_id` and concatenate with `;` per `Metric Attributes`. This
>   collision disappears once default derivation is disabled or UTF-8 /
>   reversible escaping is enabled.
> - **Partial service declarations:** When derivation is disabled, a scraped
>   target that exposes `service.name` without `service.instance.id` gets an
>   empty `instance` label rather than one taken from scrape coordinates, and
>   a target that exposes only `service.namespace` gets an empty `job` label.
>   Replicas of such a target then share series unless they set
>   `service.instance.id`.
> - **Rollout order:** Deploy consumer support for the `prometheus.job` and
>   `prometheus.instance` fallback before enabling pair storage, and disable
>   default `service.*` derivation only after downstream consumers support the
>   fallback.
> - **Enabling pair storage:** Pair storage also enables decoding of `dots`
>   and `values` escaped `target` info keys. Targets that use these schemes
>   and declare `service.*` attributes then get `job`, and `instance` where
>   declared, from their declaration rather than from the scrape coordinates.
> - **`EntityRef` entries:** Resources with `EntityRef` entries currently
>   translate like Resources without them. A future entity mapping is expected
>   to change their `job` and `instance` labels.

[metricMetadata]: https://github.com/open-telemetry/opentelemetry-proto/blob/c451441d7b73f702d1647574c730daf7786f188c/opentelemetry/proto/metrics/v1/metrics.proto#L199
