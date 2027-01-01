import SwiftData
import XCTest
@testable import FinStreak

final class HabitEngineTests: XCTestCase {
    @MainActor
    func testDividendFloorsAtZero() throws {
        let container = Persistence.makeContainer(inMemory: true)
        let context = container.mainContext
        let habit = HabitEngine.create(template: .coffeeCap, context: context)
        habit.baselineWeeklySpend = 100
        habit.baselineReady = true
        context.insert(Transaction(amount: 180, merchant: "Cafe", categoryName: "Coffee and snacks"))
        try context.save()

        let dividend = HabitEngine.dividend(for: habit, context: context)
        XCTAssertEqual(dividend.amount, 0)
        XCTAssertEqual(dividend.actualWeekly, 180)
    }

    @MainActor
    func testDividendIsBaselineMinusActual() throws {
        let container = Persistence.makeContainer(inMemory: true)
        let context = container.mainContext
        let habit = HabitEngine.create(template: .cookAtHome, context: context)
        habit.baselineWeeklySpend = 2000
        habit.baselineReady = true
        context.insert(Transaction(amount: 450, merchant: "Swiggy", categoryName: "Food delivery"))
        try context.save()

        let dividend = HabitEngine.dividend(for: habit, context: context)
        XCTAssertEqual(dividend.amount, 1550)
    }

    @MainActor
    func testAdherenceCountsCompletedCheckIns() throws {
        let container = Persistence.makeContainer(inMemory: true)
        let context = container.mainContext
        let habit = HabitEngine.create(template: .dailyLog, context: context)
        HabitEngine.checkIn(habit, status: .done, surface: "test", context: context)
        XCTAssertGreaterThan(HabitEngine.adherence(for: habit), 0)
    }
}
