# iPhone lane how-to (GCP Spot VM, no Mac)

Status: scripts written and unit-tested offline; the timings, costs and walk proof get added after the first real run.

1. Needs: `gcloud` signed in to the lab project (compute admin + IAP tunnel), `git`, a checkout of the app repo (`APP_REPO`, default `$PWD`), `PROJECT_ID`, `LANE_ZONE` (default us-west4-b).
2. `scripts/lane.sh up <lane> <branch>` creates (or starts) the Spot VM `ios-lane-<lane>` from the newest `ios-lab-toolchain-*` machine image, syncs that branch, and checks the 30-minute idle shutdown timer.
3. `scripts/lane.sh build <lane>` builds the app and test targets (`x86sim tool xcodebuild`, `LM_ENABLE_LINK_GENERATION=NO`).
4. `scripts/lane.sh test <lane>` runs the tests; narrow with `TEST_ONLY="Target/Class"` (set when you run `up`).
5. `scripts/lane.sh walk <lane>` installs the app, launches it with `-mc-api-dev`, waits `WALK_SETTLE_SECS` for the 3D scene, and takes a JPEG.
6. `scripts/lane.sh run <lane> <branch>` does up, build, test, walk and pull in one go.
7. `scripts/lane.sh pull <lane>` copies `~/lanes/<lane>/out/` (build.log, test.log, timings.txt, junit.xml, results.json, walk/walk.jpg) to `./lane-results/<lane>/`.
8. `scripts/lane.sh shell <lane> [cmd]` opens an IAP SSH session; `status` lists lane VMs.
9. Re-sync after a push: run `up <lane> <branch>` again; only changed files are rewritten, so builds stay incremental.
10. `scripts/lane.sh down <lane>` stops the VM (compute stops billing, the boot disk keeps billing); `down <lane> --delete` removes the VM and disk.
11. The VM powers itself off after 30 idle minutes (no SSH session, no build or simulator process); `up` starts it again.
12. One lane is one VM; run as many lanes as you have quota for, each with its own name.
13. Still needs a Mac: compiling `.rkassets` into `.reality` (`scripts/mac-prep.sh`) and refreshing the SDK bundle after an Xcode upgrade. Neither runs per lane.
14. Debug builds need `-mc-api-dev` to reach the catalogue; `walk` passes it by default (`LANE_LAUNCH_ARGS`).
15. Refresh the toolchain: stop the warm VM, then `scripts/lane.sh image`.
