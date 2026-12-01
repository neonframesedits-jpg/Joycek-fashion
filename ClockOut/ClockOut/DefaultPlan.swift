import Foundation

/// The template written to plan.json on first launch. Edit plan.json afterwards — not this file.
enum DefaultPlan {
    static let seed = PlanFile(
        about: "Edit this file to change your daily plan. Keys: weekday (Mon–Fri), saturday, sunday — or add a specific day like \"friday\" to override it. clockOut = time of the clock-out overlay (remove it for no overlay). Set isTask false for blocks that shouldn't be ticked, notify false to silence a block. Changes are picked up automatically.",
        days: [
            "weekday": DayTemplate(clockOut: "17:00", blocks: [
                PlanBlock(start: "07:00", title: "Prayer & daily text"),
                PlanBlock(start: "07:30", title: "Bath, tidy room"),
                PlanBlock(start: "08:00", title: "Personal Bible study"),
                PlanBlock(start: "08:30", title: "Breakfast"),
                PlanBlock(start: "09:00", end: "12:00", title: "Deep Work 1: editing in DaVinci Resolve"),
                PlanBlock(start: "12:00", end: "13:00", title: "Lunch"),
                PlanBlock(start: "13:00", end: "15:00", title: "Growth: Fiverr, job bids, TikTok, outreach"),
                PlanBlock(start: "15:00", end: "16:30", title: "Deep Work 2: finish edits / learning"),
                PlanBlock(start: "16:30", end: "17:00", title: "Shutdown: tick tasks, log spending, plan tomorrow"),
                PlanBlock(start: "17:00", title: "Clock out", isTask: false, notify: false),
            ]),
            "saturday": DayTemplate(clockOut: nil, blocks: [
                PlanBlock(start: "07:00", title: "Prayer & daily text"),
                PlanBlock(start: "09:00", end: "12:00", title: "Field service"),
                PlanBlock(start: "13:00", end: "15:00", title: "Laundry"),
                PlanBlock(start: "15:30", end: "17:00", title: "Learning session"),
            ]),
            "sunday": DayTemplate(clockOut: nil, blocks: [
                PlanBlock(start: "07:00", title: "Prayer & daily text"),
                PlanBlock(start: "10:00", end: "12:00", title: "Meeting"),
                PlanBlock(start: "13:00", end: "16:00", title: "Rest"),
                PlanBlock(start: "17:00", end: "17:30", title: "Weekly review"),
            ]),
        ]
    )
}
