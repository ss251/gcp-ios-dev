# iPhone lane how-to (GCP Spot VM, no Mac)

Needs: `gcloud` signed in to the lab project (Compute admin, IAP tunnel, service-account user for `ios-linux-lab-sa`), a checkout of the app repo, and `PROJECT_ID`. VM and disk names must start with `ios-`.
```sh
export PROJECT_ID=mc-linux-lab-h67n APP_REPO=~/work/magic-cabinet-ios   # APP_REPO defaults to $PWD
scripts/lane.sh up <lane> <branch>           # create/start ios-lane-<lane> from the newest machine image, sync the branch, ~5 min
scripts/lane.sh build <lane>                 # app + test targets, SweetPad; ~7 min cold, incremental after
scripts/lane.sh test <lane> --label u1 MagicCabinetTests/SomeClass   # one session is capped at 30 min: shard big suites
scripts/lane.sh walk <lane>                  # seeded kitchen, -mc-api-dev, waits for 3D + "<n> cabinets", saves a JPEG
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
7. Known Linux gaps: three suites are skipped by default (`SKIP_TESTING`): Plan-import OCR tests hang and one offscreen render check fails; USDZ share writes under /tmp fail, RealityKit offscreen renders differ; UI tests are 3 to 5x slower than a Mac.
