import Foundation

enum AppConstants {
    static let bundleID = "app.finstreak.ios"
    static let iCloudContainer = "iCloud.app.finstreak.ios"
    static let appGroup = "group.app.finstreak.ios"
    static let subscriptionGroupID = "21500001"

    static let monthlyProductID = "app.finstreak.ios.pro.monthly"
    static let annualProductID = "app.finstreak.ios.pro.annual"

    static let freeHabitLimit = 1
    static let proHabitLimit = 3
    static let freeBillScansPerMonth = 10
    static let freeStatementImports = 1
    static let maxNotificationsPerDay = 2
    static let duplicateWindow: TimeInterval = 10 * 60
    static let dividendWaitDays = 21
    static let baselineWeeks = 8
    static let adherenceWindowDays = 14
    static let statementMaxMonths = 6

    static let grievanceOfficerEmail = "privacy@finstreak.app"
    static let privacyPolicyURL = URL(string: "https://finstreak.app/privacy")!
    static let termsURL = URL(string: "https://finstreak.app/terms")!
}

enum HomeCurrency: String, Codable, CaseIterable, Identifiable {
    case inr = "INR"
    case usd = "USD"
    case gbp = "GBP"

    var id: String { rawValue }

    var localeIdentifier: String {
        switch self {
        case .inr: return "en_IN"
        case .usd: return "en_US"
        case .gbp: return "en_GB"
        }
    }

    var symbol: String {
        switch self {
        case .inr: return "₹"
        case .usd: return "$"
        case .gbp: return "£"
        }
    }

    static func fromRegion(_ regionCode: String?) -> HomeCurrency {
        switch regionCode?.uppercased() {
        case "IN": return .inr
        case "GB": return .gbp
        default: return .usd
        }
    }
}

enum Market: String, Codable {
    case india
    case unitedStates
    case unitedKingdom

    static func fromRegion(_ regionCode: String?) -> Market {
        switch regionCode?.uppercased() {
        case "IN": return .india
        case "GB": return .unitedKingdom
        default: return .unitedStates
        }
    }

    var showsSMSCapture: Bool { self == .india }
}

enum TransactionSource: String, Codable, CaseIterable {
    case manual
    case sms
    case applePay
    case billScan
    case statement
    case paste

    var badge: String {
        switch self {
        case .manual: return "Manual"
        case .sms: return "SMS"
        case .applePay: return "Apple Pay"
        case .billScan: return "Bill"
        case .statement: return "Statement"
        case .paste: return "Paste"
        }
    }
}

enum NeedWant: String, Codable, CaseIterable, Identifiable {
    case unset
    case need
    case want

    var id: String { rawValue }

    var label: String {
        switch self {
        case .unset: return "Unrated"
        case .need: return "Need"
        case .want: return "Want"
        }
    }
}

enum HabitTemplate: String, Codable, CaseIterable, Identifiable {
    case dailyLog
    case coffeeCap
    case cookAtHome
    case noSpendDay
    case roundUpToGoal
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dailyLog: return "Daily log"
        case .coffeeCap: return "Coffee cap"
        case .cookAtHome: return "Cook at home"
        case .noSpendDay: return "No spend day"
        case .roundUpToGoal: return "Round up to goal"
        case .custom: return "Custom habit"
        }
    }

    var defaultCue: String {
        switch self {
        case .dailyLog: return "9 pm reminder"
        case .coffeeCap: return "First coffee or chai purchase of the day"
        case .cookAtHome: return "6 pm weekday"
        case .noSpendDay: return "Chosen weekday"
        case .roundUpToGoal: return "Any logged expense"
        case .custom: return "A cue you choose"
        }
    }

    var defaultAction: String {
        switch self {
        case .dailyLog: return "Review and confirm today's spends"
        case .coffeeCap: return "Keep to 1 bought drink"
        case .cookAtHome: return "Cook dinner and skip delivery"
        case .noSpendDay: return "Make zero discretionary purchases"
        case .roundUpToGoal: return "Add the round up to the goal jar"
        case .custom: return "Complete the action"
        }
    }

    var boundCategoryName: String? {
        switch self {
        case .dailyLog: return nil
        case .coffeeCap: return "Coffee and snacks"
        case .cookAtHome: return "Food delivery"
        case .noSpendDay: return "Discretionary"
        case .roundUpToGoal: return "Savings"
        case .custom: return nil
        }
    }

    var supportsAutoCheckIn: Bool {
        switch self {
        case .coffeeCap, .cookAtHome, .noSpendDay: return true
        default: return false
        }
    }

    var cueHour: Int {
        switch self {
        case .dailyLog: return 21
        case .cookAtHome: return 18
        case .coffeeCap: return 11
        case .noSpendDay: return 20
        case .roundUpToGoal: return 21
        case .custom: return 20
        }
    }
}

enum HabitState: String, Codable {
    case active
    case paused
}

enum CheckInStatus: String, Codable {
    case done
    case missed
    case auto
}

enum AmountBand: String {
    case band0
    case band1
    case band2
    case band3
    case band4

    static func from(amount: Decimal, currency: HomeCurrency) -> AmountBand {
        let value = NSDecimalNumber(decimal: amount).doubleValue
        let thresholds: [Double]
        switch currency {
        case .inr: thresholds = [100, 500, 2_000, 10_000]
        case .usd, .gbp: thresholds = [5, 20, 75, 250]
        }
        if value < thresholds[0] { return .band0 }
        if value < thresholds[1] { return .band1 }
        if value < thresholds[2] { return .band2 }
        if value < thresholds[3] { return .band3 }
        return .band4
    }
}

enum DefaultCategories {
    static let names: [(name: String, icon: String, discretionary: Bool)] = [
        ("Coffee and snacks", "cup.and.saucer.fill", true),
        ("Food delivery", "takeoutbag.and.cup.and.straw.fill", true),
        ("Groceries", "cart.fill", false),
        ("Dining", "fork.knife", true),
        ("Transport", "bus.fill", false),
        ("Fuel", "fuelpump.fill", false),
        ("Shopping", "bag.fill", true),
        ("Pharmacy", "cross.case.fill", false),
        ("Bills and utilities", "bolt.fill", false),
        ("Rent and housing", "house.fill", false),
        ("Entertainment", "film.fill", true),
        ("Subscriptions", "repeat", false),
        ("Transfers", "arrow.left.arrow.right", false),
        ("Other", "ellipsis.circle.fill", false)
    ]

    static let discretionaryNames: Set<String> = Set(names.filter(\.discretionary).map(\.name))
}
