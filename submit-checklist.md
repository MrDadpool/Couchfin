# App Store First-Submission Checklist

Copy to each app repo. Tick every box before pressing Submit for Review.
Sources: Apple primary pages fetched 2026-10-05 (details + URLs in `apple-requirements-2026-10-05.md`) plus David's own rejection history (StarCompanion build 13, Redcue 2026-08-28).
Apple rules change. If this file is older than ~3 months, re-verify section 2 and 3 against the primary pages before relying on it.

App: (name TBD, was Couchfin)  Bundle ID: com.dadmadeanapp.couchfin  Version/build: 1.0 (1)  Date: ______  Subscription app? N (paid upfront being explored)

## 0. Open decisions (David must resolve; do not guess)
- [x] **Free trial rule (decided 2026-10-05).** Apple's own App Store subscription system auto-renews a free trial at the full price unless the user cancels. The app cannot change that. Rule: if the app offers a free trial, tell the user plainly how the trial works and that the automatic charge is how Apple's subscription system works. See "Trial disclosure" in section 7.
- [x] **IAP review screenshot size (decided 2026-10-05).** The IAP review screenshot accepts the same sizes as the marketing screenshots: Apple says to upload a screenshot that meets "any of the screenshot specifications your app supports" (https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information). Use the marketing sizes in section 5 (e.g. 1320x2868). Apple's page gives no pixel dimensions of its own.
  History, unexplained: on Redcue (2026-08-28) ASC rejected 1206x2622 and 1320x2868 for this field and accepted 640x920. The cause was never found. If ASC rejects a size again, the ASC error message is the authority; try 640 x 920 and record the result here.

## 1. Accounts and agreements (do first, these block everything)
- [ ] Apple Developer Program membership active
- [ ] Account Holder signed the latest agreements in ASC
- [ ] Subscription/IAP/paid app: Paid Apps Agreement signed, banking and tax info entered, status Active
- [ ] Selling in the EU: DSA trader status set in ASC (listed on the App Information page)

## 2. Build and upload
- [x] Built with Xcode 26+ and the iOS 26 SDK (required for uploads since 2026-04-28) Evidence (2026-12-17): Xcode 27.2, iPhoneOS 27.x SDK.
- [x] Deployment target iOS 13 or later (required for uploads since 2026-09-09) Evidence: IPHONEOS_DEPLOYMENT_TARGET = 27.0.
- [ ] Built with the iOS 27.1 SDK or later so the app is optimized for iPhone Duo (default for all apps). Every item in `iphone-duo.md` ticked
- [ ] Tested in the iPhone Duo simulator (Xcode 27.1): closed, open, partially folded, rotated. Bars go vertical on the side, nothing sits in the fold
- [ ] Bundle ID matches the ASC app record exactly
- [ ] App icon: 1024 x 1024 asset-catalog image, no placeholder art. Avoid transparency in the main App Store icon (Apple's fetched pages state no explicit alpha rule; verify in Xcode/ASC upload)
- [x] `PrivacyInfo.xcprivacy` added to the app target Evidence: Shared/Resources/PrivacyInfo.xcprivacy, present in the built iOS and Mac apps.
- [x] Required-reason APIs declared in `NSPrivacyAccessedAPITypes` with approved reasons that match real use (UserDefaults, file timestamps, disk space, etc.) Evidence (2026-12-17, codes checked against Apple's NSPrivacyAccessedAPIType doc data): UserDefaults CA92.1; FileTimestamp C617.1 (user-picked files) + DDA9.1 (app container: downloads, local library sizes); DiskSpace 85F4.1 (DownloadManager pauses downloads when space is low). Unused FileManager.availableStorage removed.
- [x] Every third-party SDK ships its own privacy manifest; binary SDKs on Apple's list are signed Evidence: manifests in GoogleCast.framework, Libmpv.framework, Defaults, MPVUI, NIOPosix, CocoaLumberjack, Factory bundles. None of the packages is on Apple's commonly-used-SDK list (checked by audit, list page not re-fetched). GoogleCast (Google binary, 4.8.6) manifest declares collected data: reflect it in App Privacy. Signatures not verified.
- [x] Info.plist `ITSAppUsesNonExemptEncryption` set (NO if only OS/exempt encryption). Without it ASC asks every upload Evidence: Couchfin/Resources/Info.plist ITSAppUsesNonExemptEncryption = false. Mac Info.plist: not confirmed.
- [x] Every protected resource used has a specific, non-blank `NSxxxUsageDescription` (camera, mic, photos, location, etc.), including resources touched by linked SDKs Evidence: Face ID, local network, location (Wi-Fi name via NEHotspotNetwork) strings present; NSBonjourServices lists Google Cast; PhotosPicker needs no string; no camera/mic/contacts/Bluetooth use. Strings use ${PRODUCT_NAME}, so they follow the rename.
- [x] Tracking? Add `NSUserTrackingUsageDescription` + call ATT. Not tracking? No ATT prompt Evidence: no IDFA, ATT or analytics SDKs.
- [ ] App Review notes must justify `NSAllowsArbitraryLoads = true` (iOS and Mac): users connect to their own self-hosted media servers, often plain HTTP on the home network.
- [ ] Tested on a real device, no crashes, no placeholder text, no dead screens Evidence: David on his iPhone Duo, 2026-12-17 (playback, licenses, Tracking).
- [ ] Archive uploaded (Xcode / Transporter), processing email received, build shows no "Missing Compliance"

## 3. App record and metadata (ASC)
Fill `metadata-worksheet.md` first, then paste.
- [ ] Name (2-30 chars; no prices, trademarks or irrelevant terms)
- [ ] Subtitle (max 30 chars)
- [ ] Description (required, max 4000 chars, plain text, no HTML)
- [ ] Keywords (required, max 100 bytes; no app/company name, no other apps' names)
- [ ] Support URL (required; works; shows real contact info)
- [ ] Privacy Policy URL (required for iOS; also reachable inside the app)
- [ ] Copyright (required, e.g. `2026 DadMadeAnApp`)
- [ ] Primary category set
- [ ] Age rating questionnaire answered honestly (required)
- [ ] Pricing set (free = set a free price)
- [ ] Availability / territories confirmed
- [ ] Version release option chosen (manual / automatic / after date)
- [ ] Description and screenshots clearly state anything that needs an extra purchase (2.3.2)
- [ ] URLs are bare text. The Description renders no Markdown

## 3b. App Accessibility (new ASC sidebar item, seen 2026-10-05, not researched)
- [ ] Open the App Accessibility page in ASC and complete whatever it asks. Requirements unverified; check Apple's page for it before first submission

## 4. App Privacy ("nutrition label")
- [ ] App Privacy questionnaire completed for the app AND its SDKs (use Xcode's aggregated privacy report)
- [ ] Clicked **Publish** on the App Privacy page (answers do not apply until published)
- [ ] Privacy policy states: what data, how collected, uses, third-party sharing, retention/deletion, how to revoke consent / request deletion (5.1.1(i))
- [ ] Collect only data relevant to core function (5.1.1)

## 5. Screenshots (marketing)
- [ ] 1 to 10 screenshots, .jpg/.jpeg/.png, no alpha/transparency
- [ ] iPhone 6.9" set uploaded: 1260x2736, 1290x2796 or 1320x2868 (portrait). Apple scales down to smaller classes
- [ ] ASC Media Manager (Amaryllis 1.0, 2026-10-05) confirms the 6.9" slot sizes above and says that set also covers iPhone 6.5" and 6.7" displays. Upload one 6.9" set and skip the 6.5" slot
- [ ] If the version page shows only a 6.5" slot (Amaryllis 1.0, 2026-10-05), open Media Manager for the 6.9" slot. The 6.5" slot accepts 1242x2688, 2688x1242, 1284x2778 or 2778x1284. The drop zone in ASC lists the accepted sizes. Trust it over this file
- [ ] Only the first 3 screenshots appear on the app installation sheet (per ASC text). Put the strongest 3 first
- [ ] iPhone Duo screenshot set uploaded (earns the "optimized for iPhone Duo" badge; **required from April 2027 for iOS 27.1 SDK builds**). Outer display 1398x2034 or 2034x1398; inner display 2007x2853 or 2853x2007 (Apple spec page, verified 2026-10-21)
- [ ] iPad 13" set uploaded if the app runs on iPad: 2064x2752 or 2048x2732
- [ ] Screenshots show the app in use, not just title art, login page or splash (2.3.3)
- [ ] Screenshots match the real app today
- [ ] Every composed screenshot opened and looked at full size before upload: no blank or white device frames, no rows half under a bar, no cut-off screens or overlapping text (On My Desk 1.0 shipped a blank frame, 2026-11-26)
- [ ] All sets consistent: same headlines in the same order, same appearance (light/dark), same demo data. One orientation/pose per set (don't mix Duo outer and inner shots in one set)
- [ ] Live screenshots can't be swapped on a live version: fixes ship with the next version (Apple: uploads only in Prepare for Submission / Rejected states)
- [ ] The IAP review screenshot field uses the same size list as above (see section 0)

## 6. App Review Information
- [ ] Contact first name, last name, email, phone (international format, +)
- [ ] Support URL and app give an easy way to reach the developer (1.5)
- [ ] Login required? Demo username + password entered, account does not expire, backend is live
- [ ] Review notes (max 4000) explain anything non-obvious: hidden/special features, hardware needed, how to reach each IAP/subscription, new changes in specific terms
- [ ] Any configured IAP not visible in the app is explained in the notes (2.1(b))

## 7. Subscriptions and IAP (skip if none)
ASC setup
- [ ] Subscription group created; localized group Display Name set
- [ ] Each subscription: reference name, product ID (cannot change after save), duration (1 wk to 1 yr; cannot change after submit), price, availability
- [ ] Localized display name and description in at least one language
- [ ] IAP review screenshot uploaded to every product (one image showing all tiers, same file each). Use a size from section 5 (see section 0)
- [ ] Review notes added per product
- [ ] First subscription added to the app version with "Add for Review" (it must ship with a new app version)
- [ ] Introductory offer / free trial configured in ASC (one intro offer per customer per group, cannot be edited once created, delete and recreate to change)

In the binary (billing, recurring charges)
- [ ] Sign-up screen shows: name, duration, what the user gets, full renewal price as the most prominent price, restore/sign-in path
- [ ] Recurring-charge statement directly under the subscribe buttons
- [ ] Cancel button directly under the subscribe button. If impossible: clear unsubscribe instructions for iOS, with the link https://apps.apple.com/account/subscriptions
- [ ] Trial disclosure (if any), shown before the user starts the trial and next to the subscribe button, states all of:
  1. Trial length and that it is free
  2. That the subscription starts automatically when the trial ends and the full price is then charged
  3. The exact price and billing period after the trial
  4. That this automatic start is how Apple's subscription system works, not something the app controls
  5. How to cancel before the trial ends (cancel button under the subscribe button, or the manage-subscriptions link)
  Example wording: "Free for 7 days, then $X.XX/month. Apple's subscription system starts the paid subscription automatically when the trial ends unless you cancel at least 24 hours before. Cancel anytime in your Apple account subscription settings."
  Verified 2026-10-05: "at least 24 hours before the trial ends" appears in Apple Media Services Terms (https://www.apple.com/legal/internet-services/itunes/us/terms.html, section I) and Apple Support (https://support.apple.com/en-us/118428). Apple's developer subscriptions page (https://developer.apple.com/app-store/subscriptions/) requires the purchase flow to state trial length and the price billed after, and does not itself give the 24-hour figure.
  Not verified: whether access continues until trial end after cancelling. Do not promise either in the copy.
- [ ] Active subscription row is tappable and opens `.manageSubscriptionsSheet` / `showManageSubscriptions`. Not a dead-end status row
- [ ] Restore Purchases works
- [ ] Subscription period at least 7 days, ongoing value, works on all the user's devices (3.1.2(a))
- [ ] Features unlocked only through IAP, no license keys or workarounds (3.1.1)

Guideline 3.1.2 Terms of Use in TWO places
- [ ] Terms of Use (EULA) link inside the app (paywall + Profile > About)
- [ ] Terms of Use link in App Store metadata. Standard EULA has no ASC field: paste into the App Description by hand, bare text:
  `Terms of Use (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`
- [ ] Privacy Policy URL on its own line beside it
- [ ] Custom EULA instead: set at App Information > License Agreement

## 8. Guideline pre-checks that cause most rejections
- [ ] 2.1 App completeness: final build, no placeholder content, all URLs functional
- [ ] 2.3 Metadata matches real behavior, no hidden or undocumented features
- [ ] 4.8 Login: if the app uses a third-party/social login for the main account, it also offers an equivalent login that limits data to name+email, can hide email, and does no ad-tracking without consent. Not needed if the app only uses its own account system
- [ ] 5.1.1(v) Account creation exists? In-app account deletion exists, easy to find, deletes the whole account (not deactivate-only). Auto-renewing sub users are told billing continues through Apple and shown how to manage it
- [ ] 5.1.2 Does not require tracking/push/location to function
- [ ] 1.5 Developer contact info current

## 9. Submit
- [ ] One build selected for the version
- [ ] ASC shows no red warnings or missing-field errors
- [ ] Add for Review, then Submit for Review
- [ ] Note the submission date and build number in `project.md`

## 10. After a rejection
- [ ] Read the message in the App Review section. Metadata-only issue? Edit the field (editable while Rejected), reply in Resolution Center, resubmit the same build (no new binary)
- [ ] Add the new cause as a checkbox in this file
- [ ] Appeals go to the App Review Board (one per rejected submission)
- [ ] Mac: every sandbox entitlement must have a feature that uses it (2.4.5 automated scan, 2026-11-19). If one is gated (off by default, Pro-only, like `network.server` for a local MCP server), name the entitlement, what uses it and how to test it in App Review notes before submitting. Resubmit after a rejection via API: PATCH `reviewSubmissionItems/{id}` `resolved:true`, then PATCH `reviewSubmissions/{id}` `submitted:true`

## Still unverified by Apple's pages (check in ASC itself)
Subtitle/secondary category/marketing URL/promo text optional status; whether Paid Apps Agreement must be Active (not just signed) to submit IAPs; full required-reason API reason codes (see Xcode and Apple's required-reason docs); where Apple wants the EULA link in metadata beyond the description. See `apple-requirements-2026-10-05.md` section 10.
