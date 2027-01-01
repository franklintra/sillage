import Charts
import SillageKit
import SwiftUI

/// The sports in a fixed order of colours, the rest in grey.
enum SportColor {
    static func of(_ sport: String, in sports: [String]) -> Color {
        let colors: [Color] = [.blue, .orange, .purple, .green]
        return sports.firstIndex(of: sport).flatMap { $0 < colors.count ? colors[$0] : nil } ?? .gray
    }

    /// `Sport.label` in the language of the person.
    static func title(_ sport: String) -> String { String(localized: String.LocalizationValue(sport)) }
}

struct TrainingCard: View {
    let data: TrainingData

    var body: some View {
        DashboardCard(title: String(localized: "Training"), symbol: "figure.run", color: .accentColor) {
            if let today = data.days.last, data.hasHeartRate {
                TrainingNumbers(day: today)
                Chart(data.days.suffix(90)) { day in
                    LineMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.fitness)).foregroundStyle(Color.accentColor)
                }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .chartXAxis { dateAxis(from: data.days.suffix(90).first?.date, to: data.days.last?.date) }
                .frame(height: 110)
                .accessibilityHidden(true)
            } else {
                let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
                Text(verbatim: MeasureText.time(hours: data.hours(from: week))).font(.title2.bold()).monospacedDigit()
                Text("This week").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct TrainingNumbers: View {
    let day: TrainingLoad.Day

    var body: some View {
        HStack(alignment: .top) {
            number("Fitness", day.fitness)
            number("Fatigue", day.fatigue)
            number("Form", day.form)
        }
    }

    private func number(_ title: LocalizedStringKey, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value, format: .number.precision(.fractionLength(0))).font(.title2.bold()).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TrainingView: View {
    enum Period: Int, CaseIterable, Identifiable {
        case quarter = 90, half = 180, year = 365
        var id: Int { rawValue }
    }

    let model: DashboardModel
    @State private var period = Period.quarter
    @State private var touchedDay: Date?
    @State private var touchedWeek: Date?

    private var start: Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1 - period.rawValue, to: calendar.startOfDay(for: .now)) ?? .now
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Period", selection: $period) { ForEach(Period.allCases) { Text("\($0.rawValue) days").tag($0) } }.pickerStyle(.segmented)
                if let problem = model.problem { ProblemLabel(problem: problem) }
                if let data = model.training {
                    if data.hasHeartRate, !data.days.isEmpty { load(data) }
                    weeks(data)
                    sports(data)
                    if !data.years.isEmpty { years(data) }
                } else {
                    ContentUnavailableView("No workout yet", systemImage: "figure.run")
                }
            }
            .padding()
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Training")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, note: LocalizedStringKey? = nil, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }

    // MARK: - Load

    @ViewBuilder private func load(_ data: TrainingData) -> some View {
        let days = data.days.filter { $0.date >= start }
        let selected = touchedDay.flatMap { date in days.last { $0.date <= date } }
        if let shown = selected ?? days.last {
            section("Fitness and fatigue", note: "Fitness is the average load of 42 days, fatigue that of 7 days. Form is the fitness less the fatigue of the day before: below zero you are tired, above you are rested.") {
                VStack(alignment: .leading, spacing: 4) {
                    TrainingNumbers(day: shown)
                    Text(verbatim: MeasureText.day(shown.date)).font(.caption).foregroundStyle(.secondary)
                }
                Chart {
                    ForEach(days) { day in
                        LineMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.fitness), series: .value("Line", "fitness"))
                            .foregroundStyle(by: .value("Line", String(localized: "Fitness")))
                        LineMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.fatigue), series: .value("Line", "fatigue"))
                            .foregroundStyle(by: .value("Line", String(localized: "Fatigue")))
                    }
                    if let selected { RuleMark(x: .value("Date", selected.date, unit: .day)).foregroundStyle(.secondary.opacity(0.4)) }
                }
                .chartForegroundStyleScale(domain: [String(localized: "Fitness"), String(localized: "Fatigue")], range: [Color.blue, Color.orange])
                .chartXSelection(value: $touchedDay)
                .chartXAxis { dateAxis(from: days.first?.date, to: days.last?.date) }
                .frame(height: 200)
                .accessibilityLabel("Fitness and fatigue")
                Text("Form").font(.subheadline.weight(.semibold))
                Chart {
                    ForEach(days) { day in
                        BarMark(x: .value("Date", day.date, unit: .day), y: .value("Form", day.form)).foregroundStyle(day.form < 0 ? Color.orange : Color.blue)
                    }
                    RuleMark(y: .value("Form", 0)).foregroundStyle(.secondary).lineStyle(.init(lineWidth: 1))
                }
                .chartXSelection(value: $touchedDay)
                .chartXAxis { dateAxis(from: days.first?.date, to: days.last?.date) }
                .frame(height: 120)
                .accessibilityLabel("Form")
            }
            section("Load per day", note: "The load comes from the length and the average heart rate of a workout. A workout without a heart rate counts for nothing.") {
                Text(verbatim: shown.load.formatted(.number.precision(.fractionLength(0))) + " · " + MeasureText.day(shown.date)).font(.subheadline).foregroundStyle(.secondary)
                Chart(days) { day in
                    BarMark(x: .value("Date", day.date, unit: .day), y: .value("Load", day.load)).foregroundStyle(Color.accentColor)
                }
                .chartXSelection(value: $touchedDay)
                .chartXAxis { dateAxis(from: days.first?.date, to: days.last?.date) }
                .frame(height: 160)
                .accessibilityLabel("Load per day")
            }
        }
    }

    // MARK: - Time

    private func weeks(_ data: TrainingData) -> some View {
        let calendar = Calendar.current
        let weeks = data.weeks.filter { $0.start >= calendar.dateInterval(of: .weekOfYear, for: start)?.start ?? start }
        let names = data.sports.filter { sport in weeks.contains { $0.sport == sport } } + (weeks.contains { $0.sport == TrainingData.other } ? [TrainingData.other] : [])
        let chosen = touchedWeek.flatMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start }
        let week = chosen ?? calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let date = week.formatted(.dateTime.day().month())
        return section("Time per week") {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: MeasureText.time(hours: weeks.filter { $0.start == week }.reduce(0) { $0 + $1.hours })).font(.title2.bold()).monospacedDigit()
                Text("Week of \(date)").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Chart {
                ForEach(weeks) { item in
                    BarMark(x: .value("Date", item.start, unit: .weekOfYear), y: .value("Hours", item.hours))
                        .foregroundStyle(by: .value("Sport", SportColor.title(item.sport)))
                }
                if let chosen { RuleMark(x: .value("Date", chosen, unit: .weekOfYear)).foregroundStyle(.secondary.opacity(0.4)) }
            }
            .chartForegroundStyleScale(domain: names.map(SportColor.title), range: names.map { SportColor.of($0, in: data.sports) })
            .chartXSelection(value: $touchedWeek)
            .frame(height: 220)
            .accessibilityLabel("Time per week")
        }
    }

    private func sports(_ data: TrainingData) -> some View {
        let totals = TrainingData.totals(data.sessions.filter { $0.start >= start }), most = totals.first?.hours ?? 1
        return section("Time by sport") {
            if totals.isEmpty { Text("No workout in this period").foregroundStyle(.secondary) }
            ForEach(totals, id: \.sport) { item in
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent { Text(verbatim: MeasureText.time(hours: item.hours)).monospacedDigit() } label: { Text(verbatim: SportColor.title(item.sport)) }
                        .font(.subheadline)
                    ProgressView(value: min(1, item.hours / max(most, 0.001))).tint(SportColor.of(item.sport, in: data.sports)).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func years(_ data: TrainingData) -> some View {
        let colors: [Color] = [.blue, .orange, .purple, .green]
        return section("Years compared", note: "Hours of training added up since 1 January.") {
            Chart {
                ForEach(data.years) { year in
                    ForEach(year.points) { point in
                        LineMark(x: .value("Date", point.date), y: .value("Hours", point.hours))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(by: .value("Year", String(year.year)))
                    }
                }
            }
            .chartForegroundStyleScale(domain: data.years.map { String($0.year) }, range: Array(colors.prefix(data.years.count)))
            .chartXAxis { AxisMarks(values: .stride(by: .month, count: 2)) { AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
            .frame(height: 220)
            .accessibilityLabel("Years compared")
            ForEach(data.years) { year in
                LabeledContent {
                    VStack(alignment: .trailing) {
                        Text(verbatim: MeasureText.time(hours: year.toDate)).monospacedDigit()
                        if year.id != data.years.first?.id {
                            Text("Whole year: \(MeasureText.time(hours: year.total))").font(.caption)
                        }
                    }
                } label: {
                    Text(verbatim: String(year.year))
                    Text("To this day of the year")
                }
                .font(.subheadline)
            }
        }
    }
}
