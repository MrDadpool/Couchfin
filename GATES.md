# Gates: Couchfin cinema redesign

Scope: Replace placeholder branding, improve first-run and media browsing, preserve playback and user preferences.

- [x] G1: Icon and in-app/tvOS assets share the new couch/play silhouette and render at their required sizes.
  EVIDENCE: SVG master/output byte equality, icon.json layer reference, and PNG headers verified; 512px mark visually reviewed.
- [x] G2: iOS simulator build succeeds with the new presentation.
  EVIDENCE: Final iOS build and launch succeeded, 58.8 seconds; build_run_sim_2026-12-04T19-39-10-141Z_pid87904_b66a2745.log. No tool-reported warnings or errors.
- [ ] G3: First-run and local browsing are visually checked on the Duo, including accessibility text and regular width.
  EVIDENCE: Duo inner screenshot /tmp/couchfin-launch-final.png; iPhone Air compact and Accessibility XXXL screenshots inspected. Automated tap actions did not change either the new source buttons or the existing Settings menu, so local-screen and playback runtime checks remain unverified.
- [x] G4: Home browsing compiles and its artwork, empty state and navigation behavior are reviewed.
  EVIDENCE: iOS compile passes, existing group empty resolution/paging/router/context-menu code reused. User explicitly deferred server runtime verification.
- [ ] G5: Settings and local playback remain reachable; existing uncommitted work is preserved.
  EVIDENCE: Existing routes and player code preserved. UI automation taps did not activate even the unchanged Settings menu on either simulator; end-to-end navigation/playback could not be established.

Launch revision: original cinematic artwork now fills the screen; headline and existing server/local actions sit over a legibility fade. iOS build/run passed in 50.1 s (build_run_sim_2026-12-04T19-45-42-389Z_pid87904_7c322395.log). Compact normal and Accessibility XXXL screenshots visually reviewed. Earlier local-navigation and complete Duo-matrix gaps remain open.
