---
name: documentation
description: Use when writing, revising, or reviewing READMEs, how-tos, design docs, API docs, docstrings, CLI help, or inline comments, including when a code change affects them.
---

# Documentation

Decide what the reader needs to do with the information. Someone reviewing a
change to how builds are retried needs to understand why it works. Someone
with a failed build needs to know which button to click.

Skip the background the reader already knows. Explain each idea in one place
and point back to it when it comes up again.

## Design documents

Explain what we want to accomplish and why the current behavior gets in the
way. Trace that behavior to the code that decides it. Use a concrete example
to show why the distinction matters, then explain the proposed change.

> We'd like to retry a build of `main` to see if we can reproduce a test
> failure. The worker checks out the tip of `main` at the start of each
> attempt. If someone pushes a commit in the meantime and the retry passes,
> we can't tell whether the test was flaky or the new commit fixed it.
>
> We could resolve `main` to a commit when we queue the build. That would
> mean the first attempt would miss any commits pushed while the build sat
> in the queue.
>
> Instead, have the worker record the commit it actually checked out. Each
> retry can then check out that commit by ID.

The two approaches differ in which commit they build on the *first* attempt.
Keep that reasoning when shortening the document. Give the reader enough
detail to disagree with the design and say why.

For a larger change, follow the example through the affected components.
A sequence diagram helps when the reader would otherwise have to piece
together the order of events.

## READMEs and usage guides

Once the feature ships, the user needs to know when to choose **Retry**:

> To build the same commit again, open the failed build and select **Retry**.
> If you've pushed a fix, start a new build of the branch to test it.

Give readers enough to complete the task without opening the source. For a
command, include where to run it, what to supply, and how to tell it worked.
Check the example against the tool and its help text. Leave implementation
details with the code unless the reader needs them to use the tool.

When troubleshooting, say exactly what to look for and where:

> If the **Commit** field on the failed build's **Summary** tab is blank,
> open the **Checkout** step in the build log to see why checkout failed.

## Code documentation

A comment at the top of a file can take a few paragraphs to explain why the
code is there, what runs it, and how the pieces fit together.

Describe a function in terms of what it does for any caller. Choose the verb
carefully. A predicate reports whether a condition holds. A validator can
reject the input. Spell out the meaning of a missing value when it affects
what the caller should do.

```go
// Revision returns the commit the worker checked out for this build.
// It returns an empty string until checkout succeeds.
```

Give a value a name like `maxAttempts` rather than adding a comment to
explain what the `3` in a loop means.

Put an inline comment where a maintainer might reasonably do something
different. Explain the consequence they'd have to work out for themselves.

```go
// A failed build can take the worker down with it. Save the commit before
// starting the build so we can still retry it.
```

## Editing

Preserve useful explanations when moving or rewriting code. When inputs or
behavior change, check the documentation of every affected function. If a
sentence is wrong, correct it wherever the claim appears. Describe the
resulting behavior directly; leave the discussion that led to it in the review.
