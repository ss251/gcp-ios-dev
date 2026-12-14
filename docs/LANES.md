# iPhone lane how-to (GCP Spot VM, no Mac)

Needs: `gcloud` signed in to the lab project (Compute admin, IAP tunnel, service-account user for the lane VMs' account) and a checkout of the app repo. Settings come from the environment or an untracked `scripts/lane.env` (copy `scripts/lane.env.example`); `LANE_SSH_USER` is the account that owns the toolchain on the image. VM and disk names must start with `ios-` (`lane.sh` refuses others).
```sh
export PROJECT_ID=<gcp-project> LANE_SSH_USER=<image-user> APP_REPO=~/work/<app-repo>   # or put them in scripts/lane.env
scripts/lane.sh up <lane> <branch>           # create/start ios-lane-<lane> from the newest machine image, sync the branch, ~5 min
scripts/lane.sh build <lane>                 # app + test targets, SweetPad; ~7 min cold, incremental after
scripts/lane.sh test <lane> --label u1 <UnitTarget>/<Suite>   # one session is capped at 30 min: shard big suites
scripts/lane.sh walk <lane>                  # launches with LANE_LAUNCH_ARGS, waits for a non-blank canvas (+ WALK_READY_REGEX), saves a JPEG
scripts/lane.sh run <lane> <branch>          # up, build, test, walk, pull
scripts/lane.sh pull <lane>                  # results to ./lane-results/<lane>/
scripts/lane.sh down <lane>                  # DELETE the VM and disk (default); --keep only stops it, the disk keeps billing
```
1. Results live on the VM in `~/lanes/<lane>/out/`: `build.log`, `test.log`, `results.json`, `junit.xml`, `results.xcresult`, `timings.txt`, `walk/walk.jpg`, and `test-<label>/` per shard.
2. Re-run `up <lane> <branch>` after a push; only changed files are rewritten, so builds stay incremental.
3. A lane VM powers off after 30 idle minutes (no SSH, no build or simulator process); delete it when finished.
4. Lanes are independent VMs (b and a zones are tried in turn on a Spot stockout); two lanes run at once, about $0.11 per lane-hour.
5. Needs a Mac: `scripts/mac-prep.sh` to compile `.rkassets` to `.reality` (changed assets) and to refresh the SDK bundle (Xcode upgrade); the current outputs are baked into the machine image (`~/lab-overlay`). The gitignored `McEngineFFI.xcframework` comes from `scripts/sync-mc-engine-xcframework.sh --from-release` in the app repo and is synced to the lane with the branch.
6. Refresh the image after a toolchain change: stop the warm VM, `IMAGE_SOURCE_VM=<vm> scripts/lane.sh image` (keeps only the newest).
7. Big unit folders: `scripts/lane-shards.py <tests-dir> <target> <n>` prints `label Target/Suite ...` lines (one `lane.sh test --label` each). The two-lane run in docs/RESULTS.md used 8 shards. One slow suite starves the others in its session, and the unreached tests then show as `timed out after 1800 s` although they pass alone; give each heavy suite (photo, plan import, assistant) its own session. A suite the script does not select is never run, so compare the ids you ran with the app's own count. Per-test session limit: `X86SIM_TEST_TIMEOUT` (default 1800 s). A second simulator on the same lane works (`PHONE_NAME=p2`, own lane dir, same build); a third did not boot.
8. UI tests that call a dev API on `localhost` get nothing on a lane: set `LANE_API_PROXY=<port>=<https://upstream>` and the lane runs `scripts/lane-proxy.py` on `127.0.0.1:<port>` for the test session (log in `out/api-proxy.log`).
9. `lane.sh up` and `lane.sh down` both refuse a VM name that does not start with `LANE_REQUIRED_PREFIX` (default `ios-`), so they cannot touch another VM in the project.
10. No test is skipped by default. `SKIP_TESTING` is only for a private config, with the reason written next to it. Known Linux differences are listed per test in docs/RESULTS.md section 8; UI tests run 3 to 17 times slower than a Mac.
11. To give UI tests the catalogue stand-in the Macs use on `127.0.0.1:3000`, put the stand-in script and its cache in a folder, then set `LANE_SERVER_DIR=<folder>`, `LANE_SERVER_CMD="python3 catalog-stub.py"` and `LANE_SERVER_PORT=3000`. `up` copies the folder to the lane; the test step starts the command in it if the port is free (log in `out/api-server.log`). Use this instead of `LANE_API_PROXY` when a Mac stand-in exists.
12. Keep one simulator per lane unless a job needs two; a finished job's extra simulator must be stopped (it holds `3` to `4 GB`). Test ids containing `()` need `\(\)`.

