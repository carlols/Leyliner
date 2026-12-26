# Releasing Leyliner

The [workflow](../.github/workflows/release.yml) is manual. Pushing a branch,
merging a PR and creating a tag do not trigger it. Preview is the default.
The manual 1.0.1 release is a useful preview fixture and cannot be published
by this workflow.

## One-time setup before enabling publication

1. Review the workflow and release script. Keep the main branch and v* tag
   protections in place. Keep CurseForge automatic packaging disabled.
2. In GitHub Settings → Environments create **release**. Allow only the
   branch **main** under selected deployment branches and tags. Require
   **flowgon** as reviewer, permit self-review for the solo maintainer and
   disable administrator bypass. Verify the rules before adding secrets.
   A missing environment can be created without protection by a workflow.
3. Generate a dedicated [CurseForge upload token](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api).
   Enter it directly as the **release environment secret** `CF_API_TOKEN`.
   Keep it out of repository secrets, chat, logs, screenshots and files.
   GitHub supplies its own short-lived job token. No personal GitHub token
   or repository webhook is needed. Revoke a suspected leaked token.
4. Confirm the first manual CurseForge submission has cleared moderation.
   Check the project ID and game version against the dashboard. Run a
   preview on main and confirm its outputs before scheduling a real release.

## Each release

1. Prepare a reviewed version PR. Align the development version in
   scripts/build.py and src/Leyliner.toc with tests/tooling.py and the
   README examples. Move player-facing changes into a single latest
   `## N.N.N` section of CHANGELOG.md. The section becomes the Markdown
   notes on both services. Keep maintenance notes out of it and use
   absolute links. Check GitHub and CurseForge images as described in
   [the handover](HANDOVER.md#release-checks).
2. Run the five [build checks](../README.md#development) in order, then
   `python tests/release_pipeline.py` and `python scripts/release.py`.
   These commands never publish. Confirm the version, digest and notes.
   Complete any applicable client testing before release approval.
3. After merge, choose Actions → Leyliner release → Run workflow on main.
   Enter the exact version without a v and select **preview**. Inspect
   the commit, ZIP name, SHA-256, game and notes in the preview step.
4. Only with explicit owner approval for the tag, GitHub release and
   CurseForge submission, dispatch **publish** on the same main revision.
   Review the verification job again before approving the deployment.
   Reject a changed commit, digest or unexpected notes.
5. The fresh job rebuilds the ZIP and checks it against the tested digest.
   It resolves exactly one Forever version, checks main and the latest
   stable release, reserves the tag, uploads to a GitHub draft, verifies
   the asset digest and publishes it. The same bytes then go to CurseForge
   project 1907004 as a Release with automatic publication after approval.
   Confirm the returned file ID in Files, then verify moderation, downloads
   and client discovery separately.

## Recovery

These services cannot publish atomically. Never blindly retry a failed
write. Check the tag target, drafts, published assets and CurseForge Files
(including pending files). A rerun cannot publish. A new dispatch is safe
only after confirming neither platform changed and the failure is resolved.

If a tag or draft exists, preserve the tag. With owner approval, complete
only missing steps against that exact revision and verified digest. If
GitHub succeeded, download its Forever asset and compare its SHA-256 with
the job log. If no CurseForge file exists after checking processing status,
use that asset and the published notes for a manual upload. For an
ambiguous timeout, confirm the outcome before submitting again.

## Compatibility

The [CurseForge upload API](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api)
accepts a game version ID. The [WoW packager](https://github.com/BigWigsMods/packager/blob/master/release.sh)
uses the WoW versions endpoint and Forever type 88568. The pipeline requires
the exact 1.60.1 entry in that family. Review the manifest, tests and mapping
together before supporting another client release.
