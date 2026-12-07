# ID Crosswalk Audit

Catch conflicting identifier mappings **before** using a lookup spreadsheet to merge or import records. A crosswalk may appear valid today even though an earlier overlap made a historical import ambiguous.

```sh
perl crosswalk.pl demo/assets.tsv 2026-07-02 10
prove -v t
```

The demo finds a legacy asset mapped to two targets during a migration, two legacy IDs assigned the same target concurrently, and active mappings with stale or missing reviews. Read the stable JSON report directly or use the exit status in a release gate.

## Input

Export a tab-separated file without spreadsheet quoting. The header is exactly `source_id`, `target_id`, `valid_from`, `valid_until`, `reviewed_on` (one tab between fields). LF and CRLF are accepted. IDs are exact, case-sensitive ASCII strings starting with a letter or digit; `.`, `_`, `:`, `/`, and `-` are allowed thereafter. Export IDs as text so leading zeros aren't lost by the spreadsheet. Dates use `YYYY-MM-DD`, 1900–9999 inclusive.

- `valid_from` is inclusive; `valid_until` is exclusive and can be blank for an open end.
- `reviewed_on` can be blank; it cannot be later than the as-of date.
- The final CLI argument is the maximum review age in calendar days. Only mappings active on the as-of date are checked for stale or missing reviews; historical and future overlaps are always checked.
- Overlapping duplicates and overlapping one-to-many and many-to-one mappings are reported. Back-to-back intervals do not conflict. This tool assumes a one-to-one crosswalk during each effective period, so intentional many-to-one aliases need separate rules before using this as a gate.
- Every overlap finding includes original spreadsheet line numbers and its exact intersection. An open end is JSON `null`.

## Exit status

| Code | Meaning |
| --- | --- |
| 0 | No findings |
| 1 | Findings in the JSON report |
| 2 | Invalid input or a file error; diagnostic on stderr |

Requires Perl 5.30+ and core modules only. All input stays local; the tool never edits the crosswalk.
