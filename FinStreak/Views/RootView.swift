import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var session: AppSession
    @Query private var settingsList: [UserSettings]

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        Group {
            if settings.faceIDEnabled && !session.unlocked {
                FaceIDLockView()
            } else if !settings.onboardingComplete {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .sheet(isPresented: $session.showQuickAdd) {
            QuickAddView()
        }
        .sheet(isPresented: $session.showScan) {
            BillScanFlowView()
        }
        .sheet(isPresented: $session.showWeeklyReview) {
            WeeklyReviewView()
        }
        .sheet(isPresented: $session.showPaywall) {
            PaywallView(trigger: session.paywallTrigger)
        }
        .sheet(item: $session.pendingDuplicate) { pending in
            DuplicateMergeSheet(pending: pending)
        }
        .sheet(isPresented: $session.showStatementImport) {
            NavigationStack {
                StatementImportView()
            }
        }
    }
}

struct FaceIDLockView: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "faceid")
                .font(.system(size: 48))
            Text("Fin Streak is locked")
                .font(.title2.bold())
            Button("Unlock with Face ID") {
                Task {
                    session.unlocked = await FaceIDGate.authenticate(reason: "Unlock Fin Streak")
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .task {
            session.unlocked = await FaceIDGate.authenticate(reason: "Unlock Fin Streak")
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
            SpendingView()
                .tabItem { Label("Spending", systemImage: "chart.bar") }
            HabitsView()
                .tabItem { Label("Habits", systemImage: "checkmark.circle") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

struct CaptureMenuButton: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        Menu {
            Button("Quick add", systemImage: "plus") { session.showQuickAdd = true }
            Button("Scan a bill", systemImage: "doc.viewfinder") { session.showScan = true }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
        }
        .accessibilityLabel("Add expense")
    }
}
