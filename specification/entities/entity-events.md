<!--- Hugo front matter used to generate the website version of this page:
linkTitle: Entity Events
weight: 3
--->

# Entity Events

**Status**: [Development](../document-status.md)

<details>
<summary>Table of Contents</summary>

<!-- START doctoc -->

- [Overview](#overview)
- [When to Use Entity Events](#when-to-use-entity-events)
- [Event Types](#event-types)
  * [Entity State Event](#entity-state-event)
  * [Entity Delete Event](#entity-delete-event)
- [Entity Relationships](#entity-relationships)
  * [Relationship Structure](#relationship-structure)
  * [Standard Relationship Types](#standard-relationship-types)
  * [Relationship Placement](#relationship-placement)
  * [Relationship Lifecycle](#relationship-lifecycle)
- [Examples](#examples)
  * [Kubernetes Pod Entity State](#kubernetes-pod-entity-state)
  * [Service and Process Relationship](#service-and-process-relationship)
  * [Identity Scope](#identity-scope)
  * [Entity Delete](#entity-delete)

<!-- END doctoc -->

</details>

## Overview

Entity events provide a way to communicate entity information as structured log events.
This approach is complementary to defining entities as part of Resource data (see [Entity Data Model](./data-model.md)).

Entity events are represented as structured events using the OpenTelemetry [Logs Data Model](../logs/data-model.md),
specifically as [Events](../logs/data-model.md#events) with a defined `EventName` and attribute structure.

## When to Use Entity Events

Entity events are particularly useful when:

1. **No Associated Telemetry**: The entity has no telemetry signals associated with it, or
   the telemetry is less important than the entity data itself.

2. **Complex Descriptive Information**: Entity descriptive information is too complex for
   simple resource attribute values. The resource attribute values are expected to be simple
   strings, but entity descriptions can contain complex values like maps and arrays
   (e.g., Kubernetes ConfigMap content, complex cloud metadata, nested tags).

3. **Entity Relationships**: The entity information needs to include relationships to other
   entities. Resource data cannot contain relationship information.

4. **Lifecycle Tracking**: There is a need to explicitly track entity lifecycle events
   (creation, state changes, deletion) independently from telemetry signals.

Entity events can be used alongside telemetry signals associated with entities to provide
additional context and relationship information.

## Event Types

Entity information is communicated through the following event types:

1. **Entity State Event** (`entity.state`): Emitted when an entity is created, when its
   attributes change, or periodically to indicate the entity still exists.

2. **Entity Delete Event** (`entity.delete`): Emitted when an entity is removed.

### Entity State Event

The Entity State Event is emitted when an entity is created, when its descriptive attributes
change, or periodically to indicate the entity still exists.

**Event Name**: `entity.state`

**Required Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.type` | string | Defines the type of the entity. MUST not change during the lifetime of the entity. For example: "service", "host", "k8s.pod". |
| `entity.id` | map<string, string> | Attributes that identify the entity, the entity's ID as defined in the [Entity Data Model](data-model.md). The scope within which the ID is unique is defined by `entity.id_scope.kind`. MUST not change during the lifetime of the entity. The map MUST contain at least one attribute. Keys and values MUST be strings. SHOULD follow OpenTelemetry [semantic conventions](https://github.com/open-telemetry/semantic-conventions) for attribute names. |

**Recommended Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.id_scope.kind` | string | The entity's [ID Scope](data-model.md#identity-scope): `global` or `local`. When absent, the ID Scope is `unspecified`; a producer that cannot determine the scope omits this attribute. |

**Optional Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.description` | map<string, AnyValue> | Descriptive (non-identifying) attributes of the entity. These attributes are not part of the entity's identity. Each Entity State event contains the complete current state of the entity's description. When absent, MUST be treated as an empty map. Follows [AnyValue](../common/README.md#anyvalue) definition: can contain scalar values, arrays, or nested maps. SHOULD follow OpenTelemetry [semantic conventions](https://github.com/open-telemetry/semantic-conventions) for attributes. |
| `entity.id_scope.entity_type` | string | The entity's [Scope Entity Type](data-model.md#identity-scope). MUST be present when `entity.id_scope.kind` is `local` and absent otherwise. |
| `entity.id_scope.entity_id` | map<string, string> | The ID of the entity that scopes this entity's ID, with the same meaning as `entity.id`: the scoping entity's ID attributes, unique within that entity's own scope. MAY be present only when `entity.id_scope.kind` is `local`. When absent, the scoping entity is taken from the event's Resource. Keys and values MUST be strings. |
| `entity.relationships` | array of maps | Relationships to other entities. Each relationship is a map containing: `type` (string, describes the relationship), `entity.type` (string, the type of the related entity), and `entity.id` (map<string, string>, identifying attributes of the related entity). When absent, MUST be treated as an empty array. |
| `entity.report.interval` | int64 (seconds) | The reporting period for this entity. MUST be a non-negative value when present. When absent, the reporting period is unknown. A value of `0` indicates that no periodic state events will be sent. A positive value indicates the interval at which periodic state events will be emitted. Can be used by receivers to determine when to expect the next event and infer that an entity is gone if events stop arriving. |

**Identity Scope**:

A consumer computes the entity's [Global Identity](data-model.md#global-identity-composition)
as defined in the Entity Data Model, with the scoping entity found as follows:

- When `entity.id_scope.entity_id` is present, the scoping entity is the entity of the Scope
  Entity Type whose ID is `entity.id_scope.entity_id`.
- Otherwise it is the entity of that type in the event's Resource.

The walk then continues from the scoping entity in the same way, using the ID Scope, Scope
Entity Type and `entity.id_scope.entity_id` from its own Entity State event, or from its entity
reference when it is on the Resource.

Like `entity.id`, `entity.id_scope.entity_id` holds only the scoping entity's own ID. A `global`
scoping entity is matched by type and ID wherever it is reported. A `local` scoping entity is
matched by type and ID among the entities reported with the same Resource as the event. If no
entity or more than one entity matches, the identity is
[unresolved](data-model.md#unresolved-identity). Relationships in `entity.relationships` do not
identify the scoping entity.

The scoping entity's ID Scope comes from its own Entity State event, which MAY be reported by
a different producer. Until the consumer has received it, the identity is unresolved. A
producer that names the scoping entity in `entity.id_scope.entity_id` SHOULD also report that
entity unless another producer does. See [Identity Scope examples](#identity-scope) for both cases.

**Timestamp Field**:

The `Timestamp` field of the LogRecord represents the time when this event was generated and sent.

**Event Emission**:

Implementations SHOULD emit Entity State events whenever entity descriptive attributes change,
and periodically based on the `entity.report.interval` value to indicate the entity still exists.
Implementations SHOULD also emit Entity Delete events when entities are removed.

**Future Considerations**:

Each Entity State event contains the complete current state of the entity. If scalability
issues arise in the future, the specification may introduce a "patch" event mechanism to
communicate only the changes rather than the full state.

### Entity Delete Event

The Entity Delete Event indicates that a particular entity is gone.

**Event Name**: `entity.delete`

**Required Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.type` | string | The type of the entity being deleted. |
| `entity.id` | map<string, string> | Attributes that identify the entity being deleted, as in the [Entity State Event](#entity-state-event). |

**Recommended Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.id_scope.kind` | string | The deleted entity's ID Scope, as in the [Entity State Event](#entity-state-event). |

**Optional Attributes**:

| Attribute | Type | Description |
| --------- | ---- | ----------- |
| `entity.id_scope.entity_type` | string | The deleted entity's Scope Entity Type, as in the [Entity State Event](#entity-state-event). MUST be present when `entity.id_scope.kind` is `local` and absent otherwise. |
| `entity.id_scope.entity_id` | map<string, string> | Identifies the entity that scopes the deleted entity's ID, as in the [Entity State Event](#entity-state-event). SHOULD be present when the entity's Entity State events carry it, so that the deletion applies to the right entity among entities of the same type that share an ID. |
| `entity.delete.reason` | string | The reason for entity deletion. Examples: "terminated", "expired", "evicted", "user_requested", "scaled_down". |

**Timestamp Field**:

The `Timestamp` field of the LogRecord represents the time when the entity was deleted.

**Delivery Guarantees**:

Transmitting Entity Delete events is not guaranteed when an entity is gone. Recipients of
entity signals MUST be prepared to handle this situation by expiring entities that are no
longer seeing Entity State events reported. The expiration mechanism is based on the
previously reported `entity.report.interval` field. Recipients can use this value to compute when
to expect the next Entity State event and, if the event does not arrive in a timely manner,
consider the entity to be gone even if the Entity Delete event was not observed.

Recipients MUST also be prepared to receive an Entity Delete event out of order, for example,
before the last Entity State event. In this case, recipients SHOULD apply state updates
regardless, as each Entity State event represents the full current state of the entity and
can be used to update a previously deleted entity record.

## Entity Relationships

Entity relationships describe how entities are connected to each other. Relationships are
embedded within Entity State events as an array of relationship descriptors.

### Relationship Structure

Each relationship in the `entity.relationships` array is a map containing:

**Required Fields**:

| Field | Type | Description |
| ----- | ---- | ----------- |
| `relationship.type` | string | The type of relationship. Describes the semantic meaning of the relationship (e.g., "scheduled_on", "contains", "depends_on"). See [Standard Relationship Types](#standard-relationship-types). |
| `entity.type` | string | The type of the target entity. |
| `entity.id` | map<string, string> | The identifying attributes of the target entity. |

**Optional Fields**:

| Field | Type | Description |
| ----- | ---- | ----------- |
| `entity.id_scope.entity_id` | map<string, string> | Identifies the entity that scopes the target's ID, with the same meaning as on the [Entity State Event](#entity-state-event). SHOULD be present when the target's [ID Scope](data-model.md#identity-scope) is `local` and its scoping entity is not the entity of that type in the event's Resource, so that targets of the same type that share an ID in different scopes are not confused. |

**Relationship Direction**:

Relationships have direction: `source --[type]--> target`, where:

- The **source** is the entity emitting the Entity State event
- The **target** is referenced in the relationship descriptor

### Standard Relationship Types

Relationship types form an open enumeration. Standard relationship types SHOULD be defined
in OpenTelemetry semantic conventions. Custom relationship types MAY be defined to represent
domain-specific relationships.

For example, a `scheduled_on` relationship type could be used to express that a workload
is scheduled on infrastructure (e.g., a Kubernetes Pod scheduled on a Node).

### Relationship Placement

When choosing which entity should contain a relationship in its `entity.relationships` array,
implementations SHOULD prefer placing relationships on the entity type with the **shorter
lifespan** or **higher churn rate**. This minimizes the total number of Entity State events
that need to be sent.

**Rationale**: Since relationships are embedded in Entity State events, every time an entity's
relationships change, a new state event must be emitted. Placing relationships on the more
stable entity would require frequent state event emissions whenever the shorter-lived entities
are created or destroyed.

**Examples**:

- **Prefer**: `k8s.pod -> part_of -> k8s.replicaset` (relationship on the pod)
  - **Rather than**: `k8s.replicaset -> contains -> k8s.pod` (relationship on the replicaset)
  - **Reason**: Pods churn frequently. With relationships on pods, only new pod state events
    are sent when pods are created/destroyed. If relationships were on the replicaset, every
    pod creation/destruction would require a new replicaset state event with an updated list
    of all contained pods.

- **Prefer**: `container -> part_of -> k8s.pod` (relationship on the container)
  - **Rather than**: `k8s.pod -> contains -> container` (relationship on the pod)
  - **Reason**: Containers may restart independently, so placing the relationship on the
    container reduces the number of pod state events.

- **Prefer**: `process -> runs_on -> host` (relationship on the process)
  - **Rather than**: `host -> hosts -> process` (relationship on the host)
  - **Reason**: Processes start and stop frequently, while hosts are long-lived.

When both entities have similar lifespans, either direction is acceptable. Semantic conventions
SHOULD provide guidance on relationship placement for common entity types.

### Relationship Lifecycle

**Creating Relationships**:
Emit an Entity State event with the new relationship included in the `entity.relationships` array.

**Updating Relationships**:
Emit a new Entity State event with the updated `entity.relationships` array reflecting the current state.

**Deleting Relationships**:
Emit a new Entity State event with the relationship removed from the `entity.relationships` array.

**Implicit Deletion**:
When an entity is deleted (Entity Delete event is emitted), all relationships where that
entity is involved are implicitly deleted. Backends SHOULD handle this accordingly.

## Examples

The following examples show the logical representation of entity events. These are NOT
actual OTLP wire format representations, but rather illustrate the semantic structure
of the events.

### Kubernetes Pod Entity State

When a Kubernetes Pod is created or its attributes change:

```
LogRecord:
  Timestamp: 2026-01-12T10:30:00.000000000Z
  EventName: entity.state
  Resource:
    k8s.cluster.name: prod-cluster
  Attributes:
    entity.type: k8s.pod
    entity.id:
      k8s.pod.uid: abc-123-def-456
    entity.id_scope.kind: global
    entity.description:
      k8s.pod.name: nginx-deployment-66b6c
      k8s.pod.labels:
        app: nginx
        version: "1.21"
        tier: frontend
      k8s.pod.phase: Running
    entity.report.interval: 60
    entity.relationships:
      - relationship.type: scheduled_on
        entity.type: k8s.node
        entity.id:
          k8s.node.uid: node-001
      - relationship.type: part_of
        entity.type: k8s.replicaset
        entity.id:
          k8s.replicaset.uid: rs-456
```

### Service and Process Relationship

A host-level OTel Collector with process scraping (e.g. `hostmetricsreceiver`) emits a
`process` entity state event. It reads process metadata from the OS (via `/proc` on Linux).

```
LogRecord:
  Timestamp: 2026-01-12T11:00:00.000000000Z
  EventName: entity.state
  Resource:
    host.id: host-abc-123
    host.name: prod-host-01
  Attributes:
    entity.type: process
    entity.id:
      process.pid: 4821
      process.start_time: 1736928900
    entity.id_scope.kind: local
    entity.id_scope.entity_type: host
    entity.description:
      process.executable.name: payment-service
      process.executable.path: /usr/bin/payment-service
      process.command_line: /usr/bin/payment-service --port 8080
    entity.report.interval: 300
```

The `service.instance` entity is emitted by an OTel SDK, which is the authoritative source:
it knows both its own service identity and the process it runs in. `service.instance` owns
the `runs_on` relationship to `process`. It also owns the `part_of` relationship to `service`,
since service instances are shorter-lived than the logical service they belong to.

```
LogRecord:
  Timestamp: 2026-01-12T11:00:00.000000000Z
  EventName: entity.state
  Resource:
    host.id: host-abc-123
    host.name: prod-host-01
  Attributes:
    entity.type: service.instance
    entity.id:
      service.instance.id: payment-service-prod-abc123
    entity.id_scope.kind: local
    entity.id_scope.entity_type: service
    entity.id_scope.entity_id:
      service.name: payment-service
    entity.description:
      service.version: "2.3.1"
    entity.report.interval: 300
    entity.relationships:
      - relationship.type: runs_on
        entity.type: process
        entity.id:
          process.pid: 4821
          process.start_time: 1736928900
      - relationship.type: part_of
        entity.type: service
        entity.id:
          service.name: payment-service
        entity.id_scope.entity_id:
          service.namespace: prod
```

The `service` entity represents the logical service. Its `service.name` is unique within a
`service.namespace`, which is a separate entity. Both are also emitted by the OTel SDK
alongside the `service.instance` entity event.

```
LogRecord:
  Timestamp: 2026-01-12T11:00:00.000000000Z
  EventName: entity.state
  Resource:
    host.id: host-abc-123
    host.name: prod-host-01
  Attributes:
    entity.type: service
    entity.id:
      service.name: payment-service
    entity.id_scope.kind: local
    entity.id_scope.entity_type: service.namespace
    entity.id_scope.entity_id:
      service.namespace: prod
    entity.report.interval: 300
```

```
LogRecord:
  Timestamp: 2026-01-12T11:00:00.000000000Z
  EventName: entity.state
  Resource:
    host.id: host-abc-123
    host.name: prod-host-01
  Attributes:
    entity.type: service.namespace
    entity.id:
      service.namespace: prod
    entity.id_scope.kind: global
    entity.report.interval: 300
```

For a service with no namespace, the SDK emits no `service.namespace` entity and reports
`entity.id_scope.kind: global` on the `service` event.

### Identity Scope

The scoping entity of a `local` entity is found either in the event's Resource or through
`entity.id_scope.entity_id`. The examples below follow the OTLP structure, where the Resource is carried
once on `ResourceLogs` and shared by the log records under it.

**Scoping entity in the Resource.** A host-level OTel Collector emits `process` entity state
events. Its Resource carries the `host` entity, so every process it reports is scoped by that
host without naming it on the event.

```
ResourceLogs:
  Resource:
    attributes:
      host.id: host-abc-123
      host.name: prod-host-01
    entity_refs:
      - type: host
        id_keys: [host.id]
        description_keys: [host.name]
        id_scope: global
  ScopeLogs:
    LogRecords:
      - Timestamp: 2026-01-12T11:00:00.000000000Z
        EventName: entity.state
        Attributes:
          entity.type: process
          entity.id:
            process.pid: 4821
            process.start_time: 1736928900
          entity.id_scope.kind: local
          entity.id_scope.entity_type: host
          entity.report.interval: 300
```

The process event has no `entity.id_scope.entity_id`, so the consumer takes the `host`
entity from the Resource. Its ID Scope is `global`, so the walk stops. The Global Identity of the process is
`{host.id, process.pid, process.start_time}`.

**Scoping entity named on the event.** A cluster-level receiver emits `k8s.container`
and `k8s.pod` entity state events. Its Resource carries the `k8s.cluster` entity, which is
not what scopes a container. The container is scoped by its Pod and names it in
`entity.id_scope.entity_id`. The Pod's own event carries the Pod's ID Scope.

```
ResourceLogs:
  Resource:
    attributes:
      k8s.cluster.uid: cluster-789
    entity_refs:
      - type: k8s.cluster
        id_keys: [k8s.cluster.uid]
        id_scope: global
  ScopeLogs:
    LogRecords:
      - Timestamp: 2026-01-12T10:30:00.000000000Z
        EventName: entity.state
        Attributes:
          entity.type: k8s.container
          entity.id:
            k8s.container.name: nginx
          entity.id_scope.kind: local
          entity.id_scope.entity_type: k8s.pod
          entity.id_scope.entity_id:
            k8s.pod.uid: abc-123-def-456
          entity.description:
            k8s.container.restart_count: 2
          entity.relationships:
            - relationship.type: part_of
              entity.type: k8s.pod
              entity.id:
                k8s.pod.uid: abc-123-def-456
      - Timestamp: 2026-01-12T10:30:00.000000000Z
        EventName: entity.state
        Attributes:
          entity.type: k8s.pod
          entity.id:
            k8s.pod.uid: abc-123-def-456
          entity.id_scope.kind: global
          entity.description:
            k8s.pod.name: nginx-deployment-66b6c
```

The consumer takes the Pod from `entity.id_scope.entity_id`. The `part_of` relationship
describes the topology and plays no role in identity. The Pod's Entity State event reports `global`, so the walk stops. The Global Identity
of the container is `{k8s.pod.uid, k8s.container.name}`. The `k8s.cluster` entity on the
Resource is not part of it. Had the consumer not received the Pod's Entity State event, the
container's identity would be unresolved until it arrives.

### Entity Delete

When the Pod is terminated:

```
LogRecord:
  Timestamp: 2026-01-12T11:00:00.000000000Z
  EventName: entity.delete
  Resource:
    k8s.cluster.name: prod-cluster
  Attributes:
    entity.type: k8s.pod
    entity.id:
      k8s.pod.uid: abc-123-def-456
    entity.id_scope.kind: global
    entity.delete.reason: terminated
```
