//
//  GitHubWidget.swift
//  CustomWidgets
//
//  Created by Sachin Agrawal on 7/16/25.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: Configuration

// Collect the username and token the widget queries with
struct GitHubConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "GitHub"
    static var description = IntentDescription("Displays a GitHub contribution graph and profile stats.")

    @Parameter(title: "Username", default: "SachinSAgrawal")
    var username: String

    // Hold the widget to enter a classic token with read access to public profile data
    @Parameter(title: "Access Token", default: "GitHub (classic)")
    var token: String
}

// Show this many trailing weeks in the contribution graph
private let displayedWeeks = 7

// MARK: Model

// Represent one graph column indexed by weekday with nil for cells that have no data
struct ContributionWeek: Codable, Hashable {
    var monthLabel: String
    var days: [Int?]
}

// Hold everything the widget draws so one fetch fills the whole face
struct GitHubData: Codable {
    var login: String
    var currentStreak: Int
    var commits: Int
    var pullRequests: Int
    var repos: Int
    var followers: Int
    var weeks: [ContributionWeek]
    var failed: Bool

    static var placeholder: GitHubData {
        GitHubData(login: "SachinSAgrawal", currentStreak: 3, commits: 1240, pullRequests: 87, repos: 29, followers: 2, weeks: sampleWeeks, failed: false)
    }

    // Keep the labeled grid on screen so only the stat rows swap out for the error text
    static func failure(login: String) -> GitHubData {
        GitHubData(login: login, currentStreak: 0, commits: 0, pullRequests: 0, repos: 0, followers: 0, weeks: GitHubService.emptyWeeks(), failed: true)
    }

    // Show a little activity so the placeholder grid isn't empty while loading
    private static var sampleWeeks: [ContributionWeek] {
        (0..<displayedWeeks).map { week in
            ContributionWeek(monthLabel: week == 0 ? "Jun" : (week == 4 ? "Jul" : ""),
                             days: (0..<7).map { ($0 + week) % 3 == 0 ? ($0 % 5) : 0 })
        }
    }
}

// MARK: Networking

// Query the GraphQL API since the REST one cannot return a contribution calendar
enum GitHubService {
    static func fetch(username: String, token: String) async -> GitHubData {
        guard let url = URL(string: "https://api.github.com/graphql") else { return .failure(login: username) }

        let query = """
        query($login:String!){
          user(login:$login){
            login
            createdAt
            repositories(ownerAffiliations:OWNER, privacy:PUBLIC){ totalCount }
            followers{ totalCount }
            pullRequests{ totalCount }
            contributionsCollection{
              contributionCalendar{
                weeks{ contributionDays{ date contributionCount weekday } }
              }
            }
          }
        }
        """

        let body: [String: Any] = [
            "query": query,
            "variables": ["login": username]
        ]

        guard let request = makeRequest(url: url, token: token, body: body) else { return .failure(login: username) }

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(GraphQLResponse.self, from: data)
            guard let user = decoded.data?.user else { return .failure(login: username) }

            let allDays = user.contributionsCollection.contributionCalendar.weeks.flatMap { $0.contributionDays }

            // Account creation year through today for the all-time commit sum
            let startYear = Int(user.createdAt.prefix(4)) ?? Calendar.current.component(.year, from: Date())
            let commits = await totalCommits(login: user.login, token: token, url: url, since: startYear)

            return GitHubData(
                login: user.login,
                currentStreak: streak(from: allDays),
                commits: commits,
                pullRequests: user.pullRequests.totalCount,
                repos: user.repositories.totalCount,
                followers: user.followers.totalCount,
                weeks: buildWeeks(from: user.contributionsCollection.contributionCalendar.weeks),
                failed: false
            )
        } catch {
            return .failure(login: username)
        }
    }

    // Sum commit contributions per year since account creation since a collection spans at most one year
    private static func totalCommits(login: String, token: String, url: URL, since startYear: Int) async -> Int {
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: Date())
        guard startYear <= currentYear else { return 0 }

        let now = ISO8601DateFormatter().string(from: Date())
        let fields = (startYear...currentYear).map { year -> String in
            let from = "\(year)-01-01T00:00:00Z"

            // Cap the current year at now since a future to date is rejected
            let to = year == currentYear ? now : "\(year)-12-31T23:59:59Z"
            return "y\(year): contributionsCollection(from:\"\(from)\", to:\"\(to)\"){ totalCommitContributions }"
        }.joined(separator: "\n")

        let query = "query($login:String!){ user(login:$login){ \(fields) } }"
        let body: [String: Any] = ["query": query, "variables": ["login": login]]
        guard let request = makeRequest(url: url, token: token, body: body) else { return 0 }

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let user = (json?["data"] as? [String: Any])?["user"] as? [String: Any] ?? [:]
            return user.values.reduce(0) { sum, value in
                sum + ((value as? [String: Any])?["totalCommitContributions"] as? Int ?? 0)
            }
        } catch {
            return 0
        }
    }

    private static func makeRequest(url: URL, token: String, body: [String: Any]) -> URLRequest? {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("CustomWidgets", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static let monthAbbreviations = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    // Convert trailing weeks into columns and label a month only if it spans two visible columns
    private static func buildWeeks(from weeks: [GraphQLWeek]) -> [ContributionWeek] {
        let recent = Array(weeks.suffix(displayedWeeks))

        // Take the month number for each column from that week's first day
        let months = recent.map { week -> Int in
            guard let firstDate = week.contributionDays.first?.date else { return 0 }
            return Int(firstDate.dropFirst(5).prefix(2)) ?? 0
        }

        let labels = monthLabels(for: months)

        return recent.enumerated().map { index, week in
            var days = [Int?](repeating: nil, count: 7)
            for day in week.contributionDays where day.weekday >= 0 && day.weekday < 7 {
                days[day.weekday] = day.contributionCount
            }
            return ContributionWeek(monthLabel: labels[index], days: days)
        }
    }

    // Label the first column of a month only if that month spans two visible columns
    private static func monthLabels(for months: [Int]) -> [String] {
        var columnsPerMonth: [Int: Int] = [:]
        for month in months { columnsPerMonth[month, default: 0] += 1 }

        var labeledMonths = Set<Int>()
        return months.map { month in
            guard month > 0, !labeledMonths.contains(month), (columnsPerMonth[month] ?? 0) >= 2 else { return "" }
            labeledMonths.insert(month)
            return monthAbbreviations[safe: month] ?? ""
        }
    }

    // Build the trailing weeks from today's calendar so a failed fetch still shows a labeled empty grid
    static func emptyWeeks() -> [ContributionWeek] {
        let calendar = Calendar.current
        let startOfWeek = calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()

        let starts = (0..<displayedWeeks).compactMap { offset in
            calendar.date(byAdding: .weekOfYear, value: offset - (displayedWeeks - 1), to: startOfWeek)
        }

        let labels = monthLabels(for: starts.map { calendar.component(.month, from: $0) })
        return labels.map { ContributionWeek(monthLabel: $0, days: [Int?](repeating: 0, count: 7)) }
    }

    // Count consecutive days with a contribution back from today
    private static func streak(from days: [GraphQLDay]) -> Int {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone.current

        let counts = Dictionary(days.map { ($0.date, $0.contributionCount) }, uniquingKeysWith: { a, _ in a })
        let calendar = Calendar.current
        var streak = 0
        var day = Date()

        // Start from yesterday when today has no contribution yet
        if let todayCount = counts[formatter.string(from: day)], todayCount == 0 {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }

        while let count = counts[formatter.string(from: day)], count > 0 {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }
}

// Index without trapping so a short week reads as nil rather than crashing
private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// GraphQL decoding
private struct GraphQLResponse: Codable { let data: GraphQLData? }
private struct GraphQLData: Codable { let user: GraphQLUser? }

// Match the query field names exactly since GraphQL keys the response by them
private struct GraphQLUser: Codable {
    let login: String
    let createdAt: String
    let repositories: GraphQLCount
    let followers: GraphQLCount
    let pullRequests: GraphQLCount
    let contributionsCollection: GraphQLContributions
}
private struct GraphQLCount: Codable { let totalCount: Int }
private struct GraphQLContributions: Codable { let contributionCalendar: GraphQLCalendar }
private struct GraphQLCalendar: Codable { let weeks: [GraphQLWeek] }
private struct GraphQLWeek: Codable { let contributionDays: [GraphQLDay] }
private struct GraphQLDay: Codable { let date: String; let contributionCount: Int; let weekday: Int }

// MARK: Cache

// Keep serving the last good fetch for a week before admitting the data can't be loaded
let gitHubCache = TimedCache<GitHubData>(key: "lastSuccessfulGitHubEntry",
                                         maximumAge: 7 * 24 * 3600)

// MARK: Timeline

// Fetch hourly and fall back to the cache whenever the API refuses
struct GitHubProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GitHubEntry {
        GitHubEntry(date: Date(), data: .placeholder)
    }

    func snapshot(for configuration: GitHubConfigurationIntent, in context: Context) async -> GitHubEntry {
        GitHubEntry(date: Date(), data: .placeholder)
    }

    func timeline(for configuration: GitHubConfigurationIntent, in context: Context) async -> Timeline<GitHubEntry> {
        // Mirror the widget configuration so the app's Settings page can show what it is using
        let now = Date()
        SharedStore.gitHubUsername = configuration.username
        SharedStore.gitHubToken = configuration.token
        SharedStore.gitHubLastAttempt = now

        var data = await GitHubService.fetch(username: configuration.username, token: configuration.token)

        // Remember the fetch's own verdict since a cache hit would otherwise report it as a success
        let fetchFailed = data.failed

        // Note when the fallback was saved so the widget can caption how old the profile is
        var cachedAt: Date?

        if fetchFailed {
            // Fall back to the last good fetch until it ages out after a week
            if let cached = gitHubCache.load() {
                data = cached
                cachedAt = gitHubCache.stored()?.savedAt
            }
        } else {
            gitHubCache.save(data)
            SharedStore.gitHubLastSuccess = now
        }

        SharedStore.gitHubLastFetchFailed = fetchFailed

        // Refresh in an hour
        return Timeline(entries: [GitHubEntry(date: now, data: data, cachedAt: cachedAt)],
                        policy: .after(now.addingTimeInterval(3600)))
    }
}

// Carry the profile data along with whether it came from a failed fetch
struct GitHubEntry: TimelineEntry {
    let date: Date
    let data: GitHubData

    // Stamp when a cached profile was saved so the widget can own up to its age
    var cachedAt: Date?
}

// MARK: View

// GitHub's contribution green reused for the header tint in dark mode
private let gitHubGreen = Color(red: 0.22, green: 0.83, blue: 0.33)

// Put the contribution graph beside the profile counters
struct GitHubWidgetEntryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: GitHubProvider.Entry

    // Use a gray gradient in light mode and the flat native dark background in dark mode
    private var background: AnyShapeStyle {
        colorScheme == .dark
            ? AnyShapeStyle(WidgetTheme.darkBackground)
            : AnyShapeStyle(Color(red: 0.42, green: 0.44, blue: 0.47).gradient)
    }

    // Say how stale a served fallback is since a week old profile otherwise reads as current
    private var cacheAge: String? {
        guard let cachedAt = entry.cachedAt else { return nil }
        return CacheAge.describe(from: cachedAt, to: entry.date)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            GitHubContributionGraph(weeks: entry.data.weeks)
                .padding(.top, 4)

            GitHubStatsView(data: entry.data, cacheAge: cacheAge)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 4)
        .foregroundColor(.white)
        .containerBackground(background, for: .widget)
    }
}

// Draw the trailing weeks as a heatmap with month labels along the top
struct GitHubContributionGraph: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let weeks: [ContributionWeek]

    private let cell: CGFloat = 13
    private let spacing: CGFloat = 3
    private let labelWidth: CGFloat = 10

    // Label only Mon Wed and Fri down the side like GitHub
    private let dayLabels = ["", "M", "", "W", "", "F", ""]

    // Bucket the day the way GitHub does so one level indexes whichever ladder is in play
    private static let levels: [ClosedRange<Int>] = [0...0, 1...2, 3...5, 6...9]

    // Encode the level as opacity in tinted mode so the heatmap still reads once the color is gone
    private static let tintedLevels: [Double] = [0.15, 0.4, 0.6, 0.8, 1.0]

    private static let darkLevels: [Color] = [
        Color(red: 0.20, green: 0.22, blue: 0.25),    // empty
        Color(red: 0.05, green: 0.27, blue: 0.16),    // #0e4429
        Color(red: 0.00, green: 0.43, blue: 0.20),    // #006d32
        Color(red: 0.15, green: 0.65, blue: 0.25),    // #26a641
        Color(red: 0.22, green: 0.83, blue: 0.33)     // #39d353
    ]

    private static let lightLevels: [Color] = [
        Color(red: 0.922, green: 0.929, blue: 0.941), // #ebedf0
        Color(red: 0.608, green: 0.914, blue: 0.659), // #9be9a8
        Color(red: 0.251, green: 0.769, blue: 0.388), // #40c463
        Color(red: 0.188, green: 0.631, blue: 0.306), // #30a14e
        Color(red: 0.129, green: 0.431, blue: 0.224)  // #216e39
    ]

    private func color(for count: Int?) -> Color {
        guard let count else { return .clear }

        let level = Self.levels.firstIndex { $0.contains(count) } ?? Self.levels.count
        guard renderingMode == .fullColor else { return .white.opacity(Self.tintedLevels[level]) }
        return (colorScheme == .dark ? Self.darkLevels : Self.lightLevels)[level]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            // Show month labels across the top of the week columns
            HStack(spacing: spacing) {
                Color.clear.frame(width: labelWidth, height: 9)
                ForEach(weeks.indices, id: \.self) { index in
                    Text(weeks[index].monthLabel)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white.opacity(0.5))
                        .fixedSize()
                        .frame(width: cell, alignment: .leading)
                }
            }

            // Show day-of-week labels on the left then one column per week
            HStack(alignment: .top, spacing: spacing) {
                VStack(spacing: spacing) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(dayLabels[row])
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundColor(.white.opacity(0.5))
                            .frame(width: labelWidth, height: cell)
                    }
                }

                ForEach(weeks.indices, id: \.self) { index in
                    VStack(spacing: spacing) {
                        ForEach(0..<7, id: \.self) { row in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(color(for: weeks[index].days[row]))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
        }
        .fixedSize()
    }
}

// List the profile counters with thousands shortened to a k suffix
struct GitHubStatsView: View {
    @Environment(\.colorScheme) private var colorScheme
    let data: GitHubData
    var cacheAge: String?

    // Drop the possessive rather than printing a stray apostrophe when no username is configured
    private var title: String {
        let login = data.login.trimmingCharacters(in: .whitespacesAndNewlines)
        return login.isEmpty ? "GitHub Stats" : "\(login)'s\nGitHub Stats"
    }

    // Shorten past a thousand so a large count still fits its column
    private func format(_ value: Int) -> String {
        if value >= 1000 {
            return String(format: "%.1fk", Double(value) / 1000)
        }
        return "\(value)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? gitHubGreen : .white)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image("GitHubMark")
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 22, height: 22)
                    .foregroundColor(.white)
                    .offset(x: 0, y: 4)
            }
            .padding(.bottom, 2)

            if data.failed {
                Text("Couldn't load data. Press and hold to check the username and token.")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.7))
            } else {
                statRow(emoji: "🔥", label: "Curr Streak", value: "\(data.currentStreak)")
                statRow(emoji: "🕐", label: "Commits", value: format(data.commits))
                statRow(emoji: "🔀", label: "Pull Reqs", value: format(data.pullRequests))
                statRow(emoji: "📦", label: "Repos", value: "\(data.repos)")
                statRow(emoji: "👥", label: "Followers", value: "\(data.followers)")
            }

            Spacer(minLength: 0)
        }

        // Tuck the stamp into the corner beside the short rows since the column has no spare height
        .overlay(alignment: .bottomTrailing) {
            if let cacheAge {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Saved")
                    Text(cacheAge)
                }
                .font(.system(size: 9))
                .foregroundColor(.white.opacity(0.55))
                .lineLimit(1)
            }
        }
    }

    private func statRow(emoji: String, label: String, value: String) -> some View {
        HStack(spacing: 5) {
            Image(uiImage: WidgetTheme.emojiImage(emoji))
                .resizable()

                // Desaturate the emoji in tinted mode to keep its shading instead of a flat silhouette
                .widgetAccentedRenderingMode(.desaturated)
                .aspectRatio(contentMode: .fit)
                .frame(width: 14, height: 14)
            Text("\(label): \(value)")
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: Widget

// Show a contribution graph and profile stats for any user
struct GitHubWidget: Widget {
    let kind: String = "GitHubWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: GitHubConfigurationIntent.self, provider: GitHubProvider()) { entry in
            GitHubWidgetEntryView(entry: entry)
                // Open the GitHub app
                .widgetURL(URL(string: "githubwidget://profile"))
        }
        .configurationDisplayName("GitHub")
        .description("Shows contribution graph and profile stats for a user.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: Preview

struct GitHubWidget_Previews: PreviewProvider {
    static var previews: some View {
        GitHubWidgetEntryView(entry: GitHubEntry(date: .now, data: .placeholder))
            .previewContext(WidgetPreviewContext(family: .systemMedium))
    }
}
