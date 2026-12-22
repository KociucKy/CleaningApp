import Foundation

// MARK: - MonthlyQuotaFulfillmentCalculating

@MainActor
protocol MonthlyQuotaFulfillmentCalculating {
	func fulfillmentCount(
		for taskID: UUID,
		from start: Date,
		through end: Date,
		context: SchedulingMonthlyQuotaContext,
		includeHistoricalChains: Bool
	) -> Int
}
