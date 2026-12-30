# Decisions

Why hob is the way it is: tradeoffs, workarounds, conventions, and "why X and not Y".
One file per decision, named `YYYY-MM-DD-short-slug.md`. The sorted folder listing is the
index. The practice comes from mob's `decisions/`.

## Format

    # Title
    - Date: YYYY-MM-DD
    - Status: accepted | proposed | superseded by <file>
    ## Context        what prompted this
    ## Decision       what we chose, and what we turned down
    ## Consequences   tradeoffs and what is still open

## Append, never rewrite

If a decision changes, add a new file and mark the old one `superseded by <new-file>`.
The one edit made in place is correcting a factual error: say what was wrong, rather than
quietly removing the claim.

## Check both directions

Before committing, ask two questions:

1. **Does this change need a new record?** It does if someone would ask in six months why
   it is like this. Commit the record with the change.
2. **Does it make an existing record wrong?** Search this folder for the mechanism you are
   changing. A record that describes what the code no longer does is worse than none.
