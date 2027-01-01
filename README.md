# Fin Streak

iPhone app that turns expense tracking into a few daily money habits and shows the currency each habit saves. Version 1 is on-device: SwiftUI, SwiftData, CloudKit private sync, Shortcuts capture, bill scan, and statement import. No backend.

## Requirements

- macOS with Xcode 26 or later
- iOS 26 iPhone simulator or device
- Apple Developer team for CloudKit, App Groups, and StoreKit on a device

This repository was generated on Linux. The project cannot be compiled here. Open it on a Mac.

## Open and run

1. Open `FinStreak.xcodeproj` in Xcode 26.
2. Select the Fin Streak target and set your Development Team.
3. Confirm the iCloud container `iCloud.app.finstreak.ios` and App Group `group.app.finstreak.ios`, or change them in `Shared/AppConstants.swift` and the entitlements files.
4. Choose an iPhone simulator running iOS 26.
5. Run the FinStreak scheme. The scheme already points at `FinStreak.storekit` for local subscription testing.
6. Run tests with Product → Test.

## What to check on a Mac

- Onboarding sets INR, USD, or GBP from the device region. India also shows the DPDP consent notice.
- Quick add opens the amount keypad first and saves a categorized expense.
- Paste to log parses HDFC, SBI, ICICI, Axis, and Kotak alert text with `Shared/Resources/sms-parser-rules.json`.
- Shortcuts actions: Log bank alert, Log expense, Check in habit.
- Bill scan uses the system document camera and `RecognizeDocumentsRequest`.
- Statement import unlocks a password PDF in memory, checks the balance, and shows the one-screen report.
- The medium Home Screen widget shows today's spend and one-tap habit check-in.
- Free limits: 1 habit, 10 bill scans a month, 1 statement import. The paywall appears after the first dividend and on the 11th scan.

## Markets

India, the United States, and the United Kingdom ship together. SMS capture setup is shown for India. Apple Pay setup is shown in all three markets. In India, Apple Pay currently covers Axis Bank credit cards, so SMS remains the main automatic path.

## Privacy

See `Docs/privacy/` for the English and Hindi DPDP notices and the 72-hour breach runbook. Raw SMS text is discarded after parsing. Statement passwords are never stored.

## Verification limits

Parser and habit unit tests cover published SMS shapes, CSV mapping, dividend math, and INR formatting. The PRD accuracy targets (95% SMS, 90% bill scan, 98% statement rows) need the labelled corpora from the 30 April 2027 gate. Shortcuts automations, Wallet transaction triggers, CloudKit sync, and Face ID need a physical iPhone.
