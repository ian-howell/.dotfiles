---
name: go-tests
description: Use when writing, restructuring, or reviewing Go tests. Keeps tests scoped to the function's own job, with minimal fixtures, no needless tables or helpers, and one subtest per behavior.
---

# Go Tests

Repository style guides and Ian's explicit instructions override these rules.

## Structure

- For tests of a single function, write one `TestFuncName` with a `t.Run` subtest per
  scenario, not top-level functions with suffixed names such as `TestFuncNameWithoutID`.
  Name subtests as short sentences that state the behavior, e.g. "a node without a
  machine fails".
- Write tables as `map[string]struct{ ... }`, not `[]struct{ ... }`, and use the map keys as
  subtest names. Cases must be independent and must not rely on map iteration order.
- Table cases hold only data (inputs and expected outputs), never functions or mock setup.
  Cases whose assertions differ, such as error paths, go in separate subtests or tables
  instead of branching on a `wantErr` field.
- Use `t.Context()`, not `context.Background()`.
- Do not create `export_test.go` shims to expose unexported internals; test through the public
  API, use an internal package test (`package foo`), or refactor the boundary.

## Assertions

- Use `github.com/stretchr/testify`, not hand-written checks with `t.Error`, `t.Errorf`,
  `t.Fatal`, or `t.Fatalf`.
- Use `require` for prerequisites: stop the current test or subtest when failure would make
  later checks unsafe or meaningless.
- Use `assert` for behavior and expected-result checks so independent failures are reported
  together.

## Test the function's own job

- Read the function first and list what it actually decides or does. Test exactly that.
- A decision made by the caller or a helper is tested there, not again here. If a function only
  writes what it is given, do not vary inputs it never inspects.
- When code is refactored, rewrite the test for the new responsibility. Do not carry an old
  test's tables and cases over and keep reshaping them.
- Delete tests along with the code they covered. Do not keep tests for removed behavior.

## Pick the smallest shape

- A function with one path gets one straight-line test: arrange, act, assert. No subtests, no
  table, no setup helper.
- Use a table only when several cases share the same setup and assertions and differ only in
  data. One-entry tables are a smell: write the plain test.
- A case that needs different fixtures or assertions is its own `t.Run`, not a table row.
- An early-return branch (a guard checked before the main logic) gets its own subtest; the
  table covers the main logic only.
- When cases vary along independent dimensions, write one top-level loop per dimension, each
  holding the others fixed. Do not nest loops or build a cross product.
- Do not test impossible states. If a value is always set (defaulted by the API, always
  written by our code), drop the guard in the code and the case in the test.

## Minimal fixtures

- Set only fields that affect the outcome of that case. Leave the rest at zero values; if zero
  values already pass a guard, do not set them to equal non-zero values.
- Build objects with inline composite literals, not a zero value followed by field assignments.
- A small inline closure is fine when it removes real repetition across cases. Do not write
  a setup function that returns several values for a test that runs once.
