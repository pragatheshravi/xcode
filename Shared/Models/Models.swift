import Foundation
import SwiftData

@Model
final class Transaction {
    var id: UUID = UUID()
    var amount: Decimal = 0
    var date: Date = Date()
    var merchant: String = ""
    var upiHandle: String = ""
    var categoryName: String = "Other"
    var needWantRaw: String = NeedWant.unset.rawValue
    var note: String = ""
    var sourceRaw: String = TransactionSource.manual.rawValue
    var isCredit: Bool = false
    var mergedIntoID: UUID?
    var createdAt: Date = Date()
    var bill: BillImage?

    init(
        amount: Decimal,
        date: Date = Date(),
        merchant: String = "",
        upiHandle: String = "",
        categoryName: String = "Other",
        needWant: NeedWant = .unset,
        note: String = "",
        source: TransactionSource = .manual,
        isCredit: Bool = false
    ) {
        self.id = UUID()
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.upiHandle = upiHandle
        self.categoryName = categoryName
        self.needWantRaw = needWant.rawValue
        self.note = note
        self.sourceRaw = source.rawValue
        self.isCredit = isCredit
        self.createdAt = Date()
    }

    var source: TransactionSource {
        get { TransactionSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var needWant: NeedWant {
        get { NeedWant(rawValue: needWantRaw) ?? .unset }
        set { needWantRaw = newValue.rawValue }
    }

    var displayName: String {
        if !merchant.isEmpty { return merchant }
        if !upiHandle.isEmpty { return upiHandle }
        return "Expense"
    }

    var isActiveSpend: Bool {
        !isCredit && mergedIntoID == nil
    }
}

@Model
final class BillImage {
    var id: UUID = UUID()
    @Attribute(.externalStorage) var imageData: Data?
    var createdAt: Date = Date()
    var transaction: Transaction?

    init(imageData: Data?) {
        self.id = UUID()
        self.imageData = imageData
        self.createdAt = Date()
    }
}

@Model
final class Category {
    var id: UUID = UUID()
    var name: String = ""
    var icon: String = "ellipsis.circle.fill"
    var monthlyLimit: Decimal = 0
    var isDiscretionary: Bool = false
    var sortOrder: Int = 0

    init(name: String, icon: String, isDiscretionary: Bool, sortOrder: Int) {
        self.id = UUID()
        self.name = name
        self.icon = icon
        self.monthlyLimit = 0
        self.isDiscretionary = isDiscretionary
        self.sortOrder = sortOrder
    }
}

@Model
final class MerchantMemory {
    var id: UUID = UUID()
    var key: String = ""
    var categoryName: String = "Other"
    var lastUsedAt: Date = Date()

    init(key: String, categoryName: String) {
        self.id = UUID()
        self.key = key.lowercased()
        self.categoryName = categoryName
        self.lastUsedAt = Date()
    }
}

@Model
final class CategoryRule {
    var id: UUID = UUID()
    var pattern: String = ""
    var categoryName: String = "Other"
    var createdAt: Date = Date()

    init(pattern: String, categoryName: String) {
        self.id = UUID()
        self.pattern = pattern
        self.categoryName = categoryName
        self.createdAt = Date()
    }
}

@Model
final class Habit {
    var id: UUID = UUID()
    var templateRaw: String = HabitTemplate.custom.rawValue
    var name: String = ""
    var cue: String = ""
    var action: String = ""
    var frequency: String = "daily"
    var boundCategoryName: String = ""
    var baselineWeeklySpend: Decimal = 0
    var baselineReady: Bool = false
    var stateRaw: String = HabitState.active.rawValue
    var weekday: Int = 1
    var cueHour: Int = 20
    var createdAt: Date = Date()
    var recoveryUntil: Date?
    var smallerVersionActive: Bool = false
    var checkIns: [CheckIn]? = []

    init(
        template: HabitTemplate,
        name: String,
        cue: String,
        action: String,
        boundCategoryName: String,
        weekday: Int = 1,
        cueHour: Int = 20
    ) {
        self.id = UUID()
        self.templateRaw = template.rawValue
        self.name = name
        self.cue = cue
        self.action = action
        self.frequency = template == .noSpendDay || template == .cookAtHome ? "weekly" : "daily"
        self.boundCategoryName = boundCategoryName
        self.weekday = weekday
        self.cueHour = cueHour
        self.createdAt = Date()
        self.checkIns = []
    }

    var template: HabitTemplate {
        get { HabitTemplate(rawValue: templateRaw) ?? .custom }
        set { templateRaw = newValue.rawValue }
    }

    var state: HabitState {
        get { HabitState(rawValue: stateRaw) ?? .active }
        set { stateRaw = newValue.rawValue }
    }
}

@Model
final class CheckIn {
    var id: UUID = UUID()
    var date: Date = Date()
    var statusRaw: String = CheckInStatus.done.rawValue
    var habit: Habit?

    init(date: Date, status: CheckInStatus, habit: Habit?) {
        self.id = UUID()
        self.date = Calendar.current.startOfDay(for: date)
        self.statusRaw = status.rawValue
        self.habit = habit
    }

    var status: CheckInStatus {
        get { CheckInStatus(rawValue: statusRaw) ?? .done }
        set { statusRaw = newValue.rawValue }
    }
}

@Model
final class Goal {
    var id: UUID = UUID()
    var name: String = "Goal jar"
    var targetAmount: Decimal = 0
    var collectedAmount: Decimal = 0

    init(name: String = "Goal jar", targetAmount: Decimal = 0) {
        self.id = UUID()
        self.name = name
        self.targetAmount = targetAmount
        self.collectedAmount = 0
    }
}

@Model
final class GoalContribution {
    var id: UUID = UUID()
    var amount: Decimal = 0
    var date: Date = Date()
    var source: String = "dividend"
    var note: String = ""

    init(amount: Decimal, source: String, note: String = "") {
        self.id = UUID()
        self.amount = amount
        self.date = Date()
        self.source = source
        self.note = note
    }
}

@Model
final class UserSettings {
    var id: UUID = UUID()
    var currencyRaw: String = HomeCurrency.usd.rawValue
    var marketRaw: String = Market.unitedStates.rawValue
    var faceIDEnabled: Bool = false
    var isPro: Bool = false
    var onboardingComplete: Bool = false
    var billScansThisMonth: Int = 0
    var billScanMonthKey: String = ""
    var statementImportCount: Int = 0
    var keepStatementFiles: Bool = false
    var dpdpConsentGiven: Bool = false
    var notificationsEnabled: Bool = false
    var firstDividendPaywallShown: Bool = false
    var automationSetupComplete: Bool = false
    var lastWeeklyReviewAt: Date?
    var createdAt: Date = Date()

    init(currency: HomeCurrency, market: Market) {
        self.id = UUID()
        self.currencyRaw = currency.rawValue
        self.marketRaw = market.rawValue
        self.createdAt = Date()
    }

    var currency: HomeCurrency {
        get { HomeCurrency(rawValue: currencyRaw) ?? .usd }
        set { currencyRaw = newValue.rawValue }
    }

    var market: Market {
        get { Market(rawValue: marketRaw) ?? .unitedStates }
        set { marketRaw = newValue.rawValue }
    }
}

@Model
final class StatementImportRecord {
    var id: UUID = UUID()
    var bank: String = ""
    var months: Int = 0
    var rowCount: Int = 0
    var balancePassed: Bool = false
    var gapAmount: Decimal = 0
    var keptOriginal: Bool = false
    var importedAt: Date = Date()
    @Attribute(.externalStorage) var keptFileData: Data?

    init(bank: String, months: Int, rowCount: Int, balancePassed: Bool, gapAmount: Decimal, keptOriginal: Bool) {
        self.id = UUID()
        self.bank = bank
        self.months = months
        self.rowCount = rowCount
        self.balancePassed = balancePassed
        self.gapAmount = gapAmount
        self.keptOriginal = keptOriginal
        self.importedAt = Date()
    }
}

@Model
final class CSVColumnMapping {
    var id: UUID = UUID()
    var bankKey: String = ""
    var dateColumn: String = ""
    var narrationColumn: String = ""
    var debitColumn: String = ""
    var creditColumn: String = ""
    var amountColumn: String = ""
    var balanceColumn: String = ""

    init(bankKey: String) {
        self.id = UUID()
        self.bankKey = bankKey
    }
}

@Model
final class PendingDuplicate {
    var id: UUID = UUID()
    var existingID: UUID = UUID()
    var incomingID: UUID = UUID()
    var createdAt: Date = Date()
    var resolved: Bool = false

    init(existingID: UUID, incomingID: UUID) {
        self.id = UUID()
        self.existingID = existingID
        self.incomingID = incomingID
        self.createdAt = Date()
    }
}

enum FinStreakSchema {
    static let models: [any PersistentModel.Type] = [
        Transaction.self,
        BillImage.self,
        Category.self,
        MerchantMemory.self,
        CategoryRule.self,
        Habit.self,
        CheckIn.self,
        Goal.self,
        GoalContribution.self,
        UserSettings.self,
        StatementImportRecord.self,
        CSVColumnMapping.self,
        PendingDuplicate.self
    ]
}
