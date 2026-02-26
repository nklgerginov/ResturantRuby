## Lessons learned

### Patterns to avoid

- **Docs/code drift**: If the architecture pivots (Rails → Sinatra), immediately update “architecture” docs to clearly label what is current vs aspirational.
- **Dependency drift**: Keep `Gemfile` aligned with runtime `require` statements; otherwise boot failures are guaranteed.
- **Hidden runtime methods**: Avoid relying on framework monkey-patches (e.g. `Hash#slice`) unless you explicitly require them.

