# WAF Trust System - Technical Documentation

This document provides detailed technical documentation for the Adaptive WAF Trust System, which solves the false positive death spiral problem by implementing trust-tiered threshold adjustments with behavioral integration.

## Table of Contents

1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Trust Levels](#trust-levels)
4. [Behavioral Signals](#behavioral-signals)
5. [Request Flow](#request-flow)
6. [Cross-System Integration](#cross-system-integration)
7. [Persistence Strategy](#persistence-strategy)
8. [Configuration](#configuration)
9. [Data Structures](#data-structures)
10. [API Reference](#api-reference)

---

## Overview

### The Problem

Traditional WAF implementations suffer from a "death spiral" when combined with connection reputation systems:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                        THE DEATH SPIRAL PROBLEM                          │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  1. New IP arrives (GOOD status)                                        │
│           │                                                             │
│           ▼                                                             │
│  2. Triggers false positive (legitimate request matches rule)           │
│           │                                                             │
│           ▼                                                             │
│  3. IP demoted to SUSPECT                                               │
│           │                                                             │
│           ▼                                                             │
│  4. Stricter rules applied to SUSPECT connections                       │
│           │                                                             │
│           ▼                                                             │
│  5. MORE false positives (stricter rules catch more edge cases)         │
│           │                                                             │
│           ▼                                                             │
│  6. IP demoted to BAD → Permanent block                                 │
│           │                                                             │
│           ▼                                                             │
│  ❌ Legitimate user permanently blocked with NO RECOVERY PATH            │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### The Solution

The Trust System breaks this death spiral with two key innovations:

1. **Threshold-based adaptation** - Adjust anomaly threshold, not rules
2. **Warning/Block separation** - Warnings don't decrease trust

```
┌─────────────────────────────────────────────────────────────────────────┐
│                     TRUST-TIERED THRESHOLD SOLUTION                      │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  1. Trusted IP (Level 2) has effective threshold = 10                   │
│           │                                                             │
│           ▼                                                             │
│  2. Request triggers WAF, scores 7                                      │
│           │                                                             │
│           ▼                                                             │
│  3. Score 7 < Threshold 10 → WARNING (not block)                        │
│           │                                                             │
│           ▼                                                             │
│  4. Warning logged, request ALLOWED                                     │
│           │                                                             │
│           ▼                                                             │
│  5. Trust NOT decreased (warnings don't hurt trust)                     │
│           │                                                             │
│           ▼                                                             │
│  ✅ Legitimate user continues normally, no death spiral                  │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Architecture

### High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         TRUST SYSTEM ARCHITECTURE                        │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  ┌──────────────────┐    ┌──────────────────┐    ┌──────────────────┐  │
│  │  DoS Protection  │    │  Bot Protection  │    │    WAF / CRS     │  │
│  │                  │    │                  │    │                  │  │
│  │  Throttle/Block  │    │     Block        │    │   Score/Block    │  │
│  └────────┬─────────┘    └────────┬─────────┘    └────────┬─────────┘  │
│           │                       │                       │            │
│           │    ┌──────────────────┴───────────────────────┘            │
│           │    │                                                       │
│           ▼    ▼                                                       │
│  ┌─────────────────────────────────────────────────────────────────┐  │
│  │                     TRUST PROFILE CACHE                          │  │
│  │  ┌───────────────────────────────────────────────────────────┐  │  │
│  │  │  Per-IP Trust Profile                                      │  │  │
│  │  │  ├── trust_level: 0-4                                      │  │  │
│  │  │  ├── clean_requests: u64                                   │  │  │
│  │  │  ├── warned_requests: u64                                  │  │  │
│  │  │  ├── blocked_requests: u64                                 │  │  │
│  │  │  ├── behavioral_adjustment: i32                            │  │  │
│  │  │  └── timestamps (last_violation, last_request, created)    │  │  │
│  │  └───────────────────────────────────────────────────────────┘  │  │
│  └─────────────────────────────────────────────────────────────────┘  │
│           │                                                            │
│           │  Background Sync (every 30s)                               │
│           ▼                                                            │
│  ┌─────────────────────────────────────────────────────────────────┐  │
│  │                           REDIS                                  │  │
│  │  fh:tenant:{id}:trust:{ip_hash} → HASH                          │  │
│  └─────────────────────────────────────────────────────────────────┘  │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### Component Relationships

```
┌─────────────────────────────────────────────────────────────────────────┐
│                      COMPONENT INTEGRATION DIAGRAM                       │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  ConnectionProfile (metrics.rs)                                         │
│  ├── ua_consistent                                                      │
│  ├── header_fingerprint_consistent         ──────────┐                  │
│  ├── burst_detected                                  │                  │
│  ├── is_known_bot                                    │                  │
│  ├── error_rate                                      │                  │
│  └── request_count                                   │                  │
│                                                      ▼                  │
│                                            ┌─────────────────┐          │
│                                            │ BehavioralSignals│          │
│                                            │ (trust.rs)      │          │
│                                            └────────┬────────┘          │
│                                                     │                   │
│                                                     ▼                   │
│                                            ┌─────────────────┐          │
│  IpTrustProfile (trust.rs)◄────────────────│trust_adjustment()│          │
│  ├── trust_level (0-4)                     └─────────────────┘          │
│  ├── behavioral_adjustment (-10 to +10)                                 │
│  └── effective_threshold(base) ─────────────────────┐                   │
│                                                     │                   │
│                                                     ▼                   │
│                                            ┌─────────────────┐          │
│                                            │ WAF Engine      │          │
│                                            │ (engine.rs)     │          │
│                                            │                 │          │
│                                            │ evaluate() with │          │
│                                            │ dynamic threshold│          │
│                                            └─────────────────┘          │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Trust Levels

### Trust Level State Machine

```
┌─────────────────────────────────────────────────────────────────────────┐
│                       TRUST LEVEL STATE MACHINE                          │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│                          ┌─────────────┐                                │
│                          │   UNKNOWN   │                                │
│                          │   Level 0   │                                │
│                          │ threshold+3 │                                │
│                          └──────┬──────┘                                │
│                                 │                                       │
│                    10 clean requests, >90% clean                        │
│                                 │                                       │
│                                 ▼                                       │
│                         ┌─────────────┐                                 │
│            ┌───────────►│ESTABLISHING │◄───────────┐                    │
│            │            │   Level 1   │            │                    │
│            │            │ threshold+0 │            │                    │
│            │            └──────┬──────┘            │                    │
│            │                   │                   │                    │
│            │      100 clean, >95% clean            │                    │
│            │                   │                   │                    │
│            │                   ▼                   │                    │
│            │            ┌─────────────┐            │                    │
│            │            │   TRUSTED   │            │                    │
│            │            │   Level 2   │            │                    │
│            │            │ threshold+5 │            │                    │
│            │            └──────┬──────┘            │                    │
│            │                   │                   │                    │
│            │              WAF block                │                    │
│            │                   │                   │                    │
│            │                   ▼                   │                    │
│  50 clean + 30min    ┌─────────────┐              │                    │
│  + >98% clean ratio  │   SUSPECT   │──────────────┘                    │
│            │         │   Level 3   │                                    │
│            └─────────│ threshold-2 │                                    │
│                      └──────┬──────┘                                    │
│                             │                                           │
│                     5+ blocks total                                     │
│                             │                                           │
│                             ▼                                           │
│                      ┌─────────────┐                                    │
│                      │  MALICIOUS  │                                    │
│                      │   Level 4   │                                    │
│                      │ instant block│                                   │
│                      └─────────────┘                                    │
│                             │                                           │
│                    Manual review only                                   │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### Trust Level Details

| Level | Name | Threshold Adjustment | Entry Criteria | Recovery Path |
|-------|------|---------------------|----------------|---------------|
| 0 | Unknown | +3 (stricter) | New IP, no history | → Level 1: 10 clean requests, >90% clean ratio |
| 1 | Establishing | +0 (normal) | Passed initial checks | → Level 2: 100 clean requests, >95% clean ratio |
| 2 | Trusted | +5 (relaxed) | Proven clean history | Maintain: >90% clean ratio |
| 3 | Suspect | -2 (strict) | Recent WAF/DoS/Bot block | → Level 1: 50 clean + 30min cooldown + >98% clean |
| 4 | Malicious | instant block | 5+ total blocks | Manual review only |

### Threshold Calculation Example

Given base threshold = 5:

| Trust Level | Adjustment | Behavioral | Final Threshold |
|-------------|------------|------------|-----------------|
| Unknown | +3 | -1 | 5 + 3 - 1 = **7** |
| Establishing | +0 | +1 | 5 + 0 + 1 = **6** |
| Trusted | +5 | +3 | 5 + 5 + 3 = **13** |
| Suspect | -2 | -2 | 5 - 2 - 2 = **1** |
| Malicious | -100 | N/A | **0** (instant block) |

---

## Behavioral Signals

### Signal Sources

Behavioral signals are extracted from the existing `ConnectionProfile` in `metrics.rs`:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                      BEHAVIORAL SIGNAL EXTRACTION                        │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  ConnectionProfile                    BehavioralSignals                 │
│  ┌────────────────────┐              ┌────────────────────┐             │
│  │ ua_consistent      │─────────────►│ ua_consistent      │             │
│  │ header_fingerprint │─────────────►│ header_fp_consistent│            │
│  │ burst_detected     │─────────────►│ burst_detected     │             │
│  │ is_known_bot       │─────────────►│ is_known_bot       │             │
│  │ errors_4xx         │───┐          │ error_rate         │◄───────┐    │
│  │ errors_5xx         │───┼─────────►│                    │        │    │
│  │ requests           │───┘          │ request_count      │────────┘    │
│  │ robots_txt_accessed│─────────────►│ robots_txt_accessed│             │
│  └────────────────────┘              └────────────────────┘             │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### Trust Adjustment Calculation

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    BEHAVIORAL TRUST ADJUSTMENT                           │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  POSITIVE SIGNALS (increase trust)                                      │
│  ├── UA consistent (10+ requests)              → +2                     │
│  ├── Header fingerprint consistent (10+ req)   → +2                     │
│  ├── Accessed robots.txt (polite crawler)      → +2                     │
│  └── Low error rate (<5%, 50+ requests)        → +4                     │
│                                                Max positive: +10         │
│                                                                         │
│  NEGATIVE SIGNALS (decrease trust)                                      │
│  ├── Burst detected                            → -3                     │
│  ├── Known bot signature matched               → -2                     │
│  ├── UA rotation detected (5+ requests)        → -3                     │
│  ├── Header fingerprint inconsistent (5+ req)  → -2                     │
│  └── High error rate (>30%)                    → -5                     │
│                                                Max negative: -10         │
│                                                                         │
│  FINAL ADJUSTMENT                                                       │
│  └── Clamped to range [-10, +10]                                        │
│  └── Applied to threshold as: behavioral / 3 (capped at ±3)            │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Request Flow

### Complete Request Processing Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│                        REQUEST PROCESSING FLOW                           │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  Request arrives                                                        │
│       │                                                                 │
│       ▼                                                                 │
│  ┌─────────────────────────────────────────┐                           │
│  │ 1. Get/create TrustProfile              │                           │
│  │    - Check in-memory cache              │                           │
│  │    - Lazy load from Redis if miss       │                           │
│  │    - Create new if not found            │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 2. Update behavioral signals            │                           │
│  │    - Every 10th request, sync from      │                           │
│  │      ConnectionProfile                  │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 3. Calculate effective_threshold        │                           │
│  │    base + trust_level_adj + behavioral  │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 4. DoS Protection                       │                           │
│  │    → Updates trust on Throttle/Block    │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 5. Bot Protection                       │                           │
│  │    → Updates trust on Block             │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 6. WAF evaluation with dynamic threshold│                           │
│  │    → Updates trust on Block/Warning     │                           │
│  └────────────────┬────────────────────────┘                           │
│                   │                                                     │
│       ▼───────────┘                                                     │
│  ┌─────────────────────────────────────────┐                           │
│  │ 7. Background: sync dirty profiles      │                           │
│  │    to Redis every 30 seconds            │                           │
│  └─────────────────────────────────────────┘                           │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### Trust Update Decision Tree

```
┌─────────────────────────────────────────────────────────────────────────┐
│                      TRUST UPDATE DECISION TREE                          │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  WAF returns anomaly_score                                              │
│       │                                                                 │
│       ▼                                                                 │
│  ┌────────────────────────┐                                            │
│  │ score == 0 ?           │                                            │
│  └───────┬────────────────┘                                            │
│          │                                                              │
│    YES   │   NO                                                         │
│    │     │                                                              │
│    │     ▼                                                              │
│    │  ┌────────────────────────┐                                       │
│    │  │ score >= threshold ?   │                                       │
│    │  └───────┬────────────────┘                                       │
│    │          │                                                         │
│    │    YES   │   NO                                                    │
│    │    │     │                                                         │
│    │    │     ▼                                                         │
│    │    │  ┌─────────────────┐                                         │
│    │    │  │ WARNING         │                                         │
│    │    │  │ Request ALLOWED │                                         │
│    │    │  │                 │                                         │
│    │    │  │ ┌─────────────┐ │                                         │
│    │    │  │ │warned_req++ │ │ ◄── KEY: Does NOT demote trust         │
│    │    │  │ └─────────────┘ │                                         │
│    │    │  └─────────────────┘                                         │
│    │    │                                                               │
│    │    ▼                                                               │
│    │  ┌─────────────────┐                                              │
│    │  │ BLOCKED         │                                              │
│    │  │ Request DENIED  │                                              │
│    │  │                 │                                              │
│    │  │ ┌─────────────┐ │                                              │
│    │  │ │blocked_req++│ │                                              │
│    │  │ │ demote()    │ │ ◄── ONLY blocks demote trust                 │
│    │  │ │ needs_sync  │ │                                              │
│    │  │ └─────────────┘ │                                              │
│    │  └─────────────────┘                                              │
│    │                                                                    │
│    ▼                                                                    │
│  ┌─────────────────┐                                                   │
│  │ CLEAN           │                                                   │
│  │ Request ALLOWED │                                                   │
│  │                 │                                                   │
│  │ ┌─────────────┐ │                                                   │
│  │ │clean_req++  │ │                                                   │
│  │ │maybe_promote│ │ ◄── Clean requests can promote trust              │
│  │ └─────────────┘ │                                                   │
│  └─────────────────┘                                                   │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Cross-System Integration

### Unified Security Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    CROSS-SYSTEM TRUST INTEGRATION                        │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                      DoS Protection                              │   │
│  │  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐          │   │
│  │  │    Allow     │  │   Throttle   │  │    Block     │          │   │
│  │  │              │  │              │  │              │          │   │
│  │  │  No trust    │  │ warned_req++ │  │ blocked_req++│          │   │
│  │  │  change      │  │ (no demote)  │  │ demote()     │          │   │
│  │  └──────────────┘  └──────────────┘  └──────────────┘          │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                    │                                    │
│                                    ▼                                    │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                      Bot Protection                              │   │
│  │  ┌──────────────┐  ┌──────────────┐                             │   │
│  │  │    Allow     │  │    Block     │                             │   │
│  │  │              │  │              │                             │   │
│  │  │  No trust    │  │ blocked_req++│                             │   │
│  │  │  change      │  │ demote()     │                             │   │
│  │  └──────────────┘  └──────────────┘                             │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                    │                                    │
│                                    ▼                                    │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                      WAF / CRS                                   │   │
│  │  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐          │   │
│  │  │    Clean     │  │   Warning    │  │    Block     │          │   │
│  │  │  (score=0)   │  │(score<thresh)│  │(score>=thresh)│         │   │
│  │  │              │  │              │  │              │          │   │
│  │  │ clean_req++  │  │ warned_req++ │  │ blocked_req++│          │   │
│  │  │maybe_promote │  │ (no demote)  │  │ demote()     │          │   │
│  │  └──────────────┘  └──────────────┘  └──────────────┘          │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## Persistence Strategy

### Hybrid Sync Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    HYBRID PERSISTENCE ARCHITECTURE                       │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                         │
│  HOT PATH (per request, ~50ns)                                         │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │  1. Check in-memory DashMap                                      │   │
│  │     └── O(1) lookup, lock-free reads                            │   │
│  │                                                                  │   │
│  │  2. Update atomics (clean/warned/blocked counters)              │   │
│  │     └── fetch_add with Relaxed ordering                         │   │
│  │                                                                  │   │
│  │  3. Mark needs_sync on trust level change                       │   │
│  │     └── AtomicBool::store                                       │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                         │
│  CACHE MISS (rare, ~1-5ms)                                             │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │  1. Async Redis HGETALL                                          │   │
│  │                                                                  │   │
│  │  2. Deserialize to IpTrustProfile                               │   │
│  │                                                                  │   │
│  │  3. Insert into in-memory cache                                 │   │
│  │                                                                  │   │
│  │  4. Continue with request                                       │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                         │
│  BACKGROUND SYNC (every 30 seconds)                                    │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │  1. Drain sync_queue (up to 100 profiles)                       │   │
│  │                                                                  │   │
│  │  2. Batch HSET to Redis via pipeline                            │   │
│  │                                                                  │   │
│  │  3. Set TTL (2 hours)                                           │   │
│  │                                                                  │   │
│  │  4. Clear needs_sync flags                                      │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

### Redis Key Schema

```
fh:tenant:{tenant_id}:trust:{ip_hash}    HASH {
    level: u8,           // 0-4
    clean: u64,          // Clean request count
    warned: u64,         // Warning count
    blocked: u64,        // Block count
    last_violation: u64, // Unix timestamp
    last_request: u64,   // Unix timestamp
    created_at: u64,     // Unix timestamp
    behavioral: i32      // Behavioral adjustment (-10 to +10)
}

TTL: 7200 seconds (2 hours)
```

---

## Configuration

### Redis Configuration Keys

```
# Enable/disable trust system
fh:tenant:{id}:crs:trust_enabled             STRING: "true" | "false"

# Threshold adjustments per trust level
fh:tenant:{id}:crs:trust_level_0_adjustment  STRING: "+3"   # Unknown
fh:tenant:{id}:crs:trust_level_1_adjustment  STRING: "+0"   # Establishing
fh:tenant:{id}:crs:trust_level_2_adjustment  STRING: "+5"   # Trusted
fh:tenant:{id}:crs:trust_level_3_adjustment  STRING: "-2"   # Suspect
fh:tenant:{id}:crs:trust_level_4_adjustment  STRING: "-100" # Malicious

# Promotion thresholds
fh:tenant:{id}:crs:trust_promote_threshold   STRING: "100"  # Clean requests to become Trusted

# Recovery settings
fh:tenant:{id}:crs:trust_recovery_cooldown   STRING: "1800" # Seconds (30 minutes)

# Feature toggles
fh:tenant:{id}:crs:trust_behavioral_enabled  STRING: "true" # Use ConnectionProfile signals
fh:tenant:{id}:crs:trust_cross_system        STRING: "true" # Integrate with DoS/Bot
```

---

## Data Structures

### IpTrustProfile

```rust
pub struct IpTrustProfile {
    // Core trust state
    pub trust_level: AtomicU8,          // 0-4
    pub clean_requests: AtomicU64,      // Requests with score == 0
    pub warned_requests: AtomicU64,     // Requests with 0 < score < threshold
    pub blocked_requests: AtomicU64,    // Requests with score >= threshold
    pub last_violation: AtomicU64,      // Unix timestamp of last block
    pub last_request: AtomicU64,        // Unix timestamp of last request
    pub created_at: u64,                // Unix timestamp of profile creation

    // Behavioral integration
    behavioral_adjustment: AtomicI32,   // -10 to +10
    behavioral_updated_at: AtomicU64,   // Unix timestamp

    // Persistence tracking
    needs_sync: AtomicBool,             // Dirty flag for Redis sync
    last_synced: AtomicU64,             // Unix timestamp
}
```

### BehavioralSignals

```rust
pub struct BehavioralSignals {
    pub ua_consistent: bool,                // Same UA across requests
    pub header_fingerprint_consistent: bool, // Consistent header patterns
    pub burst_detected: bool,               // Rapid-fire requests detected
    pub is_known_bot: bool,                 // Matches known bot signatures
    pub error_rate: f64,                    // 4xx/5xx error ratio
    pub request_count: u64,                 // Total requests observed
    pub robots_txt_accessed: bool,          // Crawler-like behavior (polite)
}
```

### TrustProfileCache

```rust
pub struct TrustProfileCache {
    // In-memory primary store
    profiles: DashMap<(String, IpAddr), Arc<IpTrustProfile>>,

    // Pending syncs
    sync_queue: SegQueue<(String, IpAddr)>,

    // Configuration
    max_profiles: usize,  // Default: 10,000
    ttl_secs: u64,        // Default: 7,200 (2 hours)
}
```

---

## API Reference

### Trust Profile Methods

| Method | Description | Return Type |
|--------|-------------|-------------|
| `effective_threshold(base: i32)` | Calculate dynamic threshold | `i32` |
| `update_after_request(score, blocked)` | Update trust state after WAF | `()` |
| `update_behavioral(signals)` | Sync behavioral signals | `()` |
| `maybe_promote()` | Check and apply promotion | `()` |
| `demote()` | Decrease trust level | `()` |

### Cache Methods

| Method | Description | Return Type |
|--------|-------------|-------------|
| `get(tenant_id, ip)` | Get profile from cache | `Option<Arc<IpTrustProfile>>` |
| `get_or_create(tenant_id, ip)` | Get or create new profile | `Arc<IpTrustProfile>` |
| `sync_to_redis(redis)` | Background sync task | `async ()` |
| `load_from_redis(tenant_id, ip, redis)` | Lazy load on miss | `async Option<Arc<IpTrustProfile>>` |

### REST API Endpoints (fh-admin)

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/tenants/{id}/trust/config` | Get trust configuration |
| PUT | `/api/tenants/{id}/trust/config` | Update trust configuration |
| GET | `/api/tenants/{id}/trust/stats` | Get trust level distribution |
| GET | `/api/tenants/{id}/trust/events` | Get recent trust events |
| GET | `/api/tenants/{id}/trust/lookup/{ip}` | Lookup IP trust profile |
| POST | `/api/tenants/{id}/trust/reset/{ip}` | Reset IP to Unknown |
| POST | `/api/tenants/{id}/trust/promote/{ip}` | Manually promote IP |
| POST | `/api/tenants/{id}/trust/demote/{ip}` | Manually demote IP |

---

## Performance Characteristics

| Operation | Latency | Notes |
|-----------|---------|-------|
| Trust lookup (cache hit) | ~50ns | DashMap O(1) |
| Trust update | ~20ns | Atomic operations |
| Behavioral extraction | ~100ns | Every 10th request |
| Cache miss + Redis | ~1-5ms | Async, non-blocking |
| Background sync | ~10ms/batch | 100 profiles per batch |

### Memory Usage

| Component | Size per IP | Notes |
|-----------|-------------|-------|
| IpTrustProfile | ~96 bytes | All atomic fields |
| Cache overhead | ~32 bytes | DashMap entry |
| **Total per IP** | **~128 bytes** | |
| **10K IPs** | **~1.2 MB** | Default max cache size |
