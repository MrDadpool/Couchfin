# Couchfin product polish review

## Acceptance checks

- Review launch, setup, sign-in, Home, Search, libraries, title details, local files, playback, and Settings.
- Preserve native navigation, saved preferences, authentication, playback behavior, and destructive-action confirmation.
- Address artwork discovery, action hierarchy, readable copy, consistent accent, error recovery, and reduced motion.
- Build iOS and verify available screens in Simulator. Explicitly distinguish source review from runtime evidence.
- Record remaining server-dependent and device-layout checks without claiming release readiness.

## Direction

Keep the existing charcoal and amber theme, cinematic launch artwork, native controls, and system typography. Hallmark is installed at ~/.codex/skills/hallmark; its app-screen principles inform this pass. Its HTML/CSS browser linter cannot validate SwiftUI.

## Review scope

Launch and icon retain the existing cinematic design. Home retains resume-first shelves and artwork spotlight. Search needs visual discovery rather than centered title buttons. Setup needs address guidance. Sign-in needs the shared accent. Playback settings need direct access. Library failures need a retry path. Title summaries and error text need readable sizing. Player controls need calmer motion and Reduce Motion support. Local empty-state instructions need simpler copy.

## Verification

Pending build and simulator review. No Jellyfin test server is available. Signed-in flows require source review and remain unverified against a live server.
