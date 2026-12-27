# Offline performance baselines

Run `python tests/performance.py` with the project interpreter, or run the
normal `python tests/run.py` suite. No game files or captures are needed.
The tests instrument an in-memory copy of assembled Lua. Only the Main is
measured. These are counts of operations, not timings, memory measurements
or estimates of frame rate.

## Reading the results

The reference is 00b100b. Each stationary run starts after setup, then
advances 600 frames of 1/60 second, with immediate synthetic packet delivery.
Solo uses a registered Main without a party. Paired adds its linked Navigator.
Window opens the registration UI for that pair. Each runs with 1, 10 and 40
links. The last three rows use one link and a fresh pair for each run.

| Scenario | Full record checks | List builds | Rows per link | Polls | Queries | Draw calls | Stock layouts |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Solo | 66 | 0 | 0 | 33 | 0 | 33 | 0 |
| Paired | 241 | 69 | 69 | 33 | 1 | 34 | 34 |
| Window | 666 | 154 | 154 | 33 | 1 | 34 | 34 |
| 100 malformed messages | 400 | 100 | 100 | 0 | 0 | 100 | 100 |
| 100 greetings from another sender | 700 | 200 | 200 | 0 | 0 | 100 | 100 |
| 60 seconds without replies | 1433 | 411 | 411 | 200 | 11 | 200 | 200 |

The report prints **total** roster rows. For example, 40 links with the
window open yield 154 x 40 = 6,160 rows. Draw calls include attempts to
hide the panel. Stock layouts count anchor resets. A query is an attempt,
not proof of delivery. The outage uses 200 steps of 0.3 seconds on Main
alone. It checks stale readiness before delivering queued requests.

## Maintaining the checks

Treat the reference counts as upper bounds. Keep probes unique and active.
If an optimisation eliminates a measured operation, review the probe and
its behavioural assertions together. Compare repeated runs before lowering
limits. Do not relax identity, consent or freshness checks to meet a budget.

The uninstrumented scenarios check unavailable inventory, decline accounting
and interruption. M-04 now requires the first fresh success after 200
quiet seconds to record one cast and send a single initial arrival notice.
The native travel tests cover the 12-second boundary, repeated presses,
mode changes, duplicate spell events and a delayed original success after
rebind. Keep both the source and packaged versions of these checks active.

Live CPU, memory, map density and destination planning costs remain unmeasured.
