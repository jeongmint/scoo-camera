import SwiftUI

/// 모리랑 운동한 날: a month of workouts (from Health) over the photos taken that day, and who grew from them.
struct WorkoutCalendarScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @State private var month = Date()
    @State private var entries: [WorkoutEntry] = []
    @State private var loading = false
    @State private var selected = Calendar.current.startOfDay(for: Date())
    private let calendar = Calendar.current
    private let log = WorkoutGrowthLog()
    private let card = Color.white.opacity(0.08)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                monthHeader
                summary
                grid
                dayDetail
                Text("운동 기록은 건강 앱에서 그때그때 읽어 와요. 앱에 따로 저장하지 않아요.")
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(20)
        }
        .glassSheet()
        .navigationTitle("모리랑 운동한 날").navigationBarTitleDisplayMode(.inline)
        .task(id: WorkoutGrowthLog.dayKey(month)) { await load() }
    }

    // MARK: Month

    private var monthHeader: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").padding(8) }
            Spacer()
            Text(month.formatted(.dateTime.year().month(.wide))).font(.title3.weight(.semibold))
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").padding(8) }
                .disabled(calendar.isDate(month, equalTo: Date(), toGranularity: .month))
        }
    }

    @ViewBuilder private var summary: some View {
        let lines = WorkoutHistory.summary(entries)
        VStack(spacing: 4) {
            if loading {
                ProgressView()
            } else if lines.isEmpty {
                Text("이 달엔 운동 기록이 없어요").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("이번 달 \(Set(entries.map { calendar.startOfDay(for: $0.start) }).count)일 운동했어요")
                    .font(.subheadline.weight(.semibold))
                Text(lines.prefix(3).joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity).padding(12)
        .background(card, in: RoundedRectangle(cornerRadius: 14))
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let cells = WorkoutHistory.cells(for: month, calendar: calendar)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                Text(day).font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                if let day { dayCell(day) } else { Color.clear.aspectRatio(3 / 4, contentMode: .fit) }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let workouts = entries(on: day)
        let photo = photos(on: day).first
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        return Button { selected = day } label: {
            ZStack {
                if let photo {
                    PhotoThumbnail(url: garden.fileURL(for: photo), maxPixel: 160)
                        .overlay(Color.black.opacity(0.25))
                } else {
                    card
                }
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topLeading) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.caption2.weight(calendar.isDateInToday(day) ? .bold : .regular))
                    .foregroundStyle(calendar.isDateInToday(day) ? Palette.sage : .white)
                    .shadow(radius: 2).padding(4)
            }
            .overlay(alignment: .bottomTrailing) {
                if let first = workouts.first {
                    Image(systemName: first.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .padding(4).background(.teal, in: Circle()).padding(3)
                        .overlay(alignment: .topTrailing) {
                            if workouts.count > 1 {
                                Text("\(workouts.count)").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                                    .padding(2).background(.orange, in: Circle()).offset(x: 2, y: -2)
                            }
                        }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Palette.sage : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)), 운동 \(workouts.count)번, 사진 \(photos(on: day).count)장")
    }

    // MARK: Day

    private var dayDetail: some View {
        let workouts = entries(on: selected)
        let credits = log.credits(on: selected)
        let shots = photos(on: selected)
        return VStack(alignment: .leading, spacing: 10) {
            Text(selected.formatted(.dateTime.month().day().weekday(.wide))).font(.headline)
            if workouts.isEmpty && shots.isEmpty {
                Text("이날은 운동도 사진도 없어요").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(workouts) { workout in
                HStack(spacing: 10) {
                    Image(systemName: workout.symbol).frame(width: 28, height: 28).background(.teal.opacity(0.3), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workout.kind).font(.subheadline.weight(.semibold))
                        Text(workout.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if workout.calories > 0 { Text("\(workout.calories)kcal").font(.caption).foregroundStyle(.orange) }
                    Text(workout.start.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            ForEach(credits, id: \.name) { credit in
                Label("\(LetterWords.withSubject(credit.name)) +\(credit.exp) EXP 받았어요", systemImage: "leaf.fill")
                    .font(.caption).foregroundStyle(Palette.sage)
            }
            if !shots.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(shots) { photo in
                            PhotoThumbnail(url: garden.fileURL(for: photo), maxPixel: 240)
                                .frame(width: 66, height: 88).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(card, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Data

    private func entries(on day: Date) -> [WorkoutEntry] {
        entries.filter { calendar.isDate($0.start, inSameDayAs: day) }
    }

    private func photos(on day: Date) -> [PhotoRecord] {
        garden.snapshot.photos.filter { calendar.isDate($0.shotDate, inSameDayAs: day) }.sorted { $0.shotDate < $1.shotDate }
    }

    private func shift(_ months: Int) {
        guard let next = calendar.date(byAdding: .month, value: months, to: month) else { return }
        month = next
        // Today in this month, else its first day.
        selected = calendar.isDate(next, equalTo: Date(), toGranularity: .month)
            ? calendar.startOfDay(for: Date())
            : calendar.dateInterval(of: .month, for: next)?.start ?? next
    }

    /// Loads the month on screen. Health answers can come late and out of order when months are flipped quickly,
    /// so an answer counts only if its task is still current and the screen still shows that month.
    private func load() async {
        let asked = month
        // Nothing from another month stays on screen while this one loads.
        entries.removeAll { !calendar.isDate($0.start, equalTo: asked, toGranularity: .month) }
        loading = true
        let found = await WorkoutHistory.month(containing: asked, calendar: calendar)
        guard !Task.isCancelled, calendar.isDate(asked, equalTo: month, toGranularity: .month) else { return }
        entries = found
        loading = false
    }
}
