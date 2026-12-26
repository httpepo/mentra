import Foundation

let calendar = Calendar.current
let daysAhead = CommandLine.arguments.dropFirst().first.flatMap { Int($0) } ?? 0
let now = calendar.date(bySettingHour: 0, minute: 5, second: 0, of: calendar.date(byAdding: .day, value: daysAhead, to: .now)!)!
let today = calendar.startOfDay(for: now)
let thisMinute = calendar.dateInterval(of: .minute, for: now)!.start

func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
func next(_ components: DateComponents, after day: Date = today.addingTimeInterval(-1)) -> Date {
    calendar.nextDate(after: day, matching: components, matchingPolicy: .strict)!
}
func text(_ date: Date, _ format: String, _ language: String = "en_US") -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: language)
    formatter.dateFormat = format
    return formatter.string(from: date)
}

struct Expectation {
    var typed: String
    var title: String
    var first: Date
    var last: Date?
    var times: String?
    var selected = today
    var typedAt = now

    var draft: EventDraft {
        guard let times else { return EventDraft(title: title, start: first, end: last ?? first, isAllDay: true) }
        let clocks = times.split(separator: "-").map { $0.split(separator: ":").map { Int($0)! } }
        let ends = clocks.map { calendar.date(bySettingHour: $0[0], minute: $0[1], second: 0, of: first)! }
        let nights = last.map { calendar.dateComponents([.day], from: first, to: $0).day! } ?? (ends[1] > ends[0] ? 0 : 1)
        let end = calendar.date(byAdding: .day, value: nights, to: ends[1])!
        return EventDraft(title: title, start: ends[0], end: end, isAllDay: false)
    }
}

func timed(_ typed: String, _ title: String, _ first: Date, _ times: String, on selected: Date = today) -> Expectation {
    Expectation(typed: typed, title: title, first: first, times: times, selected: selected)
}
func stay(_ typed: String, _ title: String, _ first: Date, to last: Date, _ times: String) -> Expectation {
    Expectation(typed: typed, title: title, first: first, last: last, times: times)
}
func allDay(_ typed: String, _ title: String, _ first: Date, to last: Date? = nil, on selected: Date = today) -> Expectation {
    Expectation(typed: typed, title: title, first: first, last: last, selected: selected)
}

let tomorrow = day(1), later = day(45), number = calendar.component(.day, from: day(20))
var expectations = [
    timed("Almoço com Ana amanhã às 13h", "Almoço com Ana", tomorrow, "13:00-14:00"),
    timed("amanhã às 13h almoço com Ana", "almoço com Ana", tomorrow, "13:00-14:00"),
    timed("Call com Pedro amanhã 9h-10h", "Call com Pedro", tomorrow, "9:00-10:00"),
    timed("Reunião amanhã das 14h às 15h30", "Reunião", tomorrow, "14:00-15:30"),
    timed("Reunião das 14 às 15h amanhã", "Reunião", tomorrow, "14:00-15:00"),
    timed("Reunião 10 às 12h", "Reunião", today, "10:00-12:00"),
    timed("Reunião das 2 às 4", "Reunião", today, "14:00-16:00"),
    timed("Reunião 14:00-15:30 amanhã", "Reunião", tomorrow, "14:00-15:30"),
    timed("Festa amanhã 22h-1h", "Festa", tomorrow, "22:00-1:00"),
    timed("Treino 10h30", "Treino", today, "10:30-11:30"),
    timed("Treino 10h30", "Treino", day(3), "10:30-11:30", on: day(3)),
    timed("Treino hoje 10h30", "Treino", today, "10:30-11:30", on: day(3)),
    timed("Reunião às 15", "Reunião", today, "15:00-16:00"),
    timed("Reunião às 10 e meia", "Reunião", today, "10:30-11:30"),
    timed("Almoço amanhã ao meio-dia e meia", "Almoço", tomorrow, "12:30-13:30"),
    timed("Sala 12 às 10h", "Sala 12", today, "10:00-11:00"),
    timed("Voo TAP 88 amanhã 23:40", "Voo TAP 88", tomorrow, "23:40-0:40"),
    timed("Corrida amanhã de manhã", "Corrida", tomorrow, "9:00-10:00"),
    timed("Reunião amanhã à tarde com Ana", "Reunião com Ana", tomorrow, "15:00-16:00"),
    timed("Jantar hoje às 20h", "Jantar", today, "20:00-21:00"),
    timed("Jantar amanhã com Ana", "Jantar com Ana", tomorrow, "19:00-20:00"),
    timed("Jantar às 8", "Jantar", today, "20:00-21:00"),
    timed("Jantar amanhã às 8 da noite", "Jantar", tomorrow, "20:00-21:00"),
    timed("Reunião amanhã às 9 da manhã", "Reunião", tomorrow, "9:00-10:00"),
    timed("Café da manhã amanhã com Ana", "Café da manhã com Ana", tomorrow, "9:00-10:00"),
    timed("Reunião de 1h amanhã às 14h", "Reunião", tomorrow, "14:00-15:00"),
    timed("Reunião amanhã às 14h por 2h", "Reunião", tomorrow, "14:00-16:00"),
    timed("Consulta em 3 dias às 9h", "Consulta", day(3), "9:00-10:00"),
    timed("Reunião semana que vem 10h", "Reunião", day(7), "10:00-11:00"),
    timed("Lunch with Ana tomorrow at 1pm", "Lunch with Ana", tomorrow, "13:00-14:00"),
    timed("Lunch @ 1pm with Ana", "Lunch with Ana", today, "13:00-14:00"),
    timed("Lunch 12:30-1:30", "Lunch", today, "12:30-13:30"),
    timed("Dinner tomorrow with Sam", "Dinner with Sam", tomorrow, "19:00-20:00"),
    timed("Dinner tonight at 8", "Dinner", today, "20:00-21:00"),
    timed("Dinner tomorrow at 8 p.m.", "Dinner", tomorrow, "20:00-21:00"),
    timed("Dinner from 6 to 8", "Dinner", today, "18:00-20:00"),
    timed("Dinner 7pm to 9", "Dinner", today, "19:00-21:00"),
    timed("Dentist tomorrow at 2:30", "Dentist", tomorrow, "14:30-15:30"),
    timed("Shift from 9 to 5", "Shift", today, "9:00-17:00"),
    timed("Standup tomorrow 9am-9:30am", "Standup", tomorrow, "9:00-9:30"),
    timed("Meeting tomorrow 11-1pm", "Meeting", tomorrow, "11:00-13:00"),
    timed("Meeting from 2 to 3:30pm tomorrow", "Meeting", tomorrow, "14:00-15:30"),
    timed("1h meeting tomorrow at 2pm", "meeting", tomorrow, "14:00-15:00"),
    timed("Call at noon tomorrow", "Call", tomorrow, "12:00-13:00"),
    timed("1:1 with Ana tomorrow at 3pm", "1:1 with Ana", tomorrow, "15:00-16:00"),
    timed("Cena mañana a las 9 de la noche", "Cena", tomorrow, "21:00-22:00"),
    timed("Reunião dia \(number) às 10h", "Reunião", day(20), "10:00-11:00"),
    timed("Reunião dia \(number) - 10h", "Reunião", day(20), "10:00-11:00"),
    timed("Reunião \(text(later, "d 'de' MMMM", "pt_BR")) às 10h", "Reunião", later, "10:00-11:00"),
    timed("Call \(text(later, "MMM d")) - 2pm", "Call", later, "14:00-15:00"),
    allDay("Pagar boleto dia \(number)", "Pagar boleto", day(20)),
    allDay("Aniversário da Bia \(text(later, "d 'de' MMMM", "pt_BR"))", "Aniversário da Bia", later),
    allDay("Trip \(text(later, "MMMM d"))", "Trip", later),
    allDay("Férias de \(text(later, "d 'de' MMMM", "pt_BR")) a \(text(day(48), "d 'de' MMMM", "pt_BR"))", "Férias", later, to: day(48)),
    allDay("Vacation \(text(later, "MMM d")) - \(text(day(48), "MMM d"))", "Vacation", later, to: day(48)),
    allDay("Café amanhã com Ana", "Café com Ana", tomorrow),
    allDay("Report due tomorrow", "Report due", tomorrow),
    allDay("Prova em 2 semanas", "Prova", day(14)),
    allDay("Comprar pão", "Comprar pão", day(3), on: day(3)),
    allDay("Comprar 2 pães", "Comprar 2 pães", today),
    allDay("Segunda reunião com Ana", "reunião com Ana", next(DateComponents(weekday: 2), after: today)),
    allDay("Segunda parcela do carro", "Segunda parcela do carro", today),
    allDay("Minha segunda reunião com Ana", "Minha segunda reunião com Ana", today),
    allDay("Ligar para 11 98888-1234", "Ligar para 11 98888-1234", today),
    allDay("Trabalhar em uma apresentação", "Trabalhar em uma apresentação", today),
    allDay("", EventDraft.untitled, today),
]
expectations += [
    timed("Flight tomorrow morning at 6", "Flight", tomorrow, "6:00-7:00"),
    timed("Academia amanhã de manhã às 6", "Academia", tomorrow, "6:00-7:00"),
    timed("Breakfast tomorrow at 6", "Breakfast", tomorrow, "6:00-7:00"),
    timed("Morning run tomorrow at 6", "Morning run", tomorrow, "6:00-7:00"),
    timed("Voo amanhã às 2 da madrugada", "Voo", tomorrow, "2:00-3:00"),
    timed("Hike from 6 to 10am", "Hike", today, "6:00-10:00"),
    timed("Turno das 6 às 14", "Turno", today, "6:00-14:00"),
    timed("Trabalho de 9 às 18h", "Trabalho", today, "9:00-18:00"),
    timed("Party from 9 to 1am", "Party", today, "21:00-1:00"),
    timed("Party 10pm to midnight", "Party", today, "22:00-0:00"),
    timed("Reunião das 14h até às 16h", "Reunião", today, "14:00-16:00"),
    timed("Reunião entre as 14h e as 16h", "Reunião", today, "14:00-16:00"),
    timed("Almoço do meio-dia às 14h", "Almoço", today, "12:00-14:00"),
    timed("Reunião das 9h ao meio-dia", "Reunião", today, "9:00-12:00"),
    timed("Meeting tomorrow 2-4", "Meeting", tomorrow, "14:00-16:00"),
    timed("Dinner 8-10", "Dinner", today, "20:00-22:00"),
    timed("Tomorrow at 3 call Bob", "call Bob", tomorrow, "15:00-16:00"),
    timed("Reunião de 1h30min às 14h", "Reunião", today, "14:00-15:30"),
    timed("Meeting at 2pm for 1.5 hours", "Meeting", today, "14:00-15:30"),
    timed("Reunião às 14h por meia hora", "Reunião", today, "14:00-14:30"),
    timed("30-minute call tomorrow at 2pm", "call", tomorrow, "14:00-14:30"),
    timed("Aula 5 - 19h", "Aula 5", today, "19:00-20:00"),
    timed("Movie night tomorrow", "Movie night", tomorrow, "19:00-20:00"),
    timed("Dentist on the 3rd floor tomorrow at 9am", "Dentist on the 3rd floor", tomorrow, "9:00-10:00"),
    timed("Bom dia amanhã às 9h", "Bom dia", tomorrow, "9:00-10:00"),
    timed("Série A às 16h", "Série A", today, "16:00-17:00"),
    timed("Segunda via do RG às 10h", "Segunda via do RG", today, "10:00-11:00"),
    timed("SAT prep at 9am", "SAT prep", today, "9:00-10:00"),
    timed("Consulta dia \(number) de manhã às 9h", "Consulta", day(20), "9:00-10:00"),
    timed("Consulta dia 1º às 9h", "Consulta", next(DateComponents(day: 1)), "9:00-10:00"),
    timed("Dentista 5/1 às 14h", "Dentista", next(DateComponents(month: 1, day: 5)), "14:00-15:00"),
    timed("Reunião \(text(later, "d 'de' MMMM", "pt_BR")) 10 às 12h", "Reunião", later, "10:00-12:00"),
    timed("Review \(text(later, "MMM d")) 10am-12pm", "Review", later, "10:00-12:00"),
    allDay("Trip \(text(day(-2), "MMM d")) - \(text(day(2), "MMM d"))", "Trip", day(-2), to: day(2)),
    allDay("Offsite \(text(later, "MMMM d"))th-\(text(day(47), "d"))th", "Offsite", later, to: day(47)),
    allDay("Férias de 5 a 8", "Férias de 5 a 8", today),
    allDay("Buy 1/2 kg flour", "Buy 1/2 kg flour", today),
    allDay("24/7 support", "24/7 support", today),
]
let lastOfCourse = next(DateComponents(month: 11, day: 22)), sunday = next(DateComponents(weekday: 1))
let weekend = max(calendar.date(byAdding: .day, value: -1, to: sunday)!, today)
expectations += [
    timed("Compras na 25 de março amanhã às 9h", "Compras na 25 de março", tomorrow, "9:00-10:00"),
    timed("Feira na Rua 7 de Setembro amanhã às 8h", "Feira na Rua 7 de Setembro", tomorrow, "8:00-9:00"),
    timed("Visita apto 12a amanhã às 15h", "Visita apto 12a", tomorrow, "15:00-16:00"),
    timed("Sair 7h para a reunião das 9h amanhã", "Sair para a reunião das 9h", tomorrow, "7:00-8:00"),
    timed("Exame em jejum de 8 horas amanhã às 7h", "Exame em jejum de 8 horas", tomorrow, "7:00-8:00"),
    timed("Tomar remédio de 8 em 8 horas amanhã às 14h", "Tomar remédio de 8 em 8 horas", tomorrow, "14:00-15:00"),
    timed("Plantão de 12h amanhã às 7h", "Plantão", tomorrow, "7:00-19:00"),
    timed("Aula 40 min com o Leo amanhã às 18h", "Aula com o Leo", tomorrow, "18:00-18:40"),
    timed("Meeting at half past 3 tomorrow", "Meeting", tomorrow, "15:30-16:30"),
    timed("Consulta amanhã quinze para as 8", "Consulta", tomorrow, "7:45-8:45"),
    timed("Cita mañana a las 8 y cuarto", "Cita", tomorrow, "8:15-9:15"),
    timed("Reunião às três amanhã", "Reunião", tomorrow, "15:00-16:00"),
    timed("Dinner tomorrow 630pm", "Dinner", tomorrow, "18:30-19:30"),
    timed("Cinema amanhã às 8", "Cinema", tomorrow, "20:00-21:00"),
    timed("Uber amanhã às 6", "Uber", tomorrow, "6:00-7:00"),
    timed("Chá da tarde amanhã", "Chá da tarde", tomorrow, "16:00-17:00"),
    timed("Reunião amanhã no fim da tarde", "Reunião", tomorrow, "17:00-18:00"),
    timed("Missa da noite amanhã às 19h", "Missa da noite", tomorrow, "19:00-20:00"),
    timed("Training tomorrow 9-5 with Sam", "Training with Sam", tomorrow, "9:00-17:00"),
    timed("Reunião 2a feira às 15h", "Reunião", next(DateComponents(weekday: 2), after: today), "15:00-16:00"),
    Expectation(typed: "Ligar para Bia às 8", title: "Ligar para Bia", first: today, times: "20:00-21:00", typedAt: now.addingTimeInterval(17 * 3600)),
    Expectation(typed: "Standup 9:30", title: "Standup", first: today, times: "9:30-10:30", typedAt: now.addingTimeInterval(17 * 3600)),
    allDay("Curso dias 21 e 22 de novembro", "Curso", calendar.date(byAdding: .day, value: -1, to: lastOfCourse)!, to: lastOfCourse),
    allDay("Workshop Nov 20, 21 and 22", "Workshop", calendar.date(byAdding: .day, value: -2, to: lastOfCourse)!, to: lastOfCourse),
    allDay("Praia no fim de semana", "Praia", weekend, to: sunday),
    allDay("Pagar R$ 1.500,00 de aluguel amanhã", "Pagar R$ 1.500,00 de aluguel", tomorrow),
    allDay("Renovar o seguro em dez dias", "Renovar o seguro", day(10)),
]
for (typed, title, minutes) in [("Treino daqui a 2 horas", "Treino", 120), ("Treino em 30 minutos", "Treino", 30), ("Reunião em 1h30", "Reunião", 90),
                                ("Ligar daqui a uma hora", "Ligar", 60), ("Gym in 2 hours", "Gym", 120), ("Call in half an hour", "Call", 30)] {
    let start = thisMinute.addingTimeInterval(Double(minutes) * 60)
    let times = [start, start.addingTimeInterval(3600)].map { text($0, "H:mm") }.joined(separator: "-")
    expectations.append(timed(typed, title, calendar.startOfDay(for: start), times))
}
for offset in 1...6 {
    let short = text(day(offset), "EEEE", "pt_BR").split(separator: "-")[0], english = text(day(offset), "EEEE")
    expectations += [
        timed("Reunião \(short) às 15h com Ana", "Reunião com Ana", day(offset), "15:00-16:00"),
        timed("Aula 10h \(short)", "Aula", day(offset), "10:00-11:00"),
        timed("Jantar na \(short) com Ana", "Jantar com Ana", day(offset), "19:00-20:00"),
        timed("Meeting \(english) at 3pm with Ana", "Meeting with Ana", day(offset), "15:00-16:00"),
        allDay("Aula \(short)", "Aula", day(offset)),
        allDay("Meeting on \(english) with Ana", "Meeting with Ana", day(offset)),
        timed("Meeting \(english) 2 to 3pm", "Meeting", day(offset), "14:00-15:00"),
        timed("Workshop \(english) 9am-5pm", "Workshop", day(offset), "9:00-17:00"),
        timed("Meeting \(english) afternoon 2-4", "Meeting", day(offset), "14:00-16:00"),
        timed("Dinner \(english) 8", "Dinner", day(offset), "20:00-21:00"),
        timed("Churrasco \(short) 12h às 18h", "Churrasco", day(offset), "12:00-18:00"),
        timed("Reunião \(short) com Ana às 10h", "Reunião com Ana", day(offset), "10:00-11:00"),
        timed("\(short.capitalized) happy hour às 18h", "happy hour", day(offset), "18:00-19:00"),
        timed("Yoga every \(english) at 7am", "Yoga every \(english)", day(offset), "7:00-8:00"),
        allDay("Reunião \(short) com o time", "Reunião com o time", day(offset)),
        timed("Piscina na tarde de \(short)", "Piscina", day(offset), "15:00-16:00"),
        timed("Haircut \(text(day(offset), "EEE")) 3pm", "Haircut", day(offset), "15:00-16:00"),
        timed("Festa \(short), dia \(text(day(offset + 7), "d")), às 20h", "Festa", day(offset + 7), "20:00-21:00"),
        timed("Almoço em família \(short) \(text(day(offset + 7), "d/M/yyyy")) às 13h", "Almoço em família", day(offset + 7), "13:00-14:00"),
        stay("Retiro \(short) 19h até \(text(day(offset + 2), "EEEE", "pt_BR")) 15h", "Retiro", day(offset), to: day(offset + 2), "19:00-15:00"),
    ]
}
var weeks = Calendar(identifier: .iso8601)
weeks.timeZone = calendar.timeZone
let nextWeek = weeks.date(byAdding: .day, value: 7, to: weeks.dateInterval(of: .weekOfYear, for: now)!.start)!
expectations += [
    timed("Meeting next week Monday at 3pm", "Meeting", nextWeek, "15:00-16:00"),
    timed("Meeting Tuesday next week at 3pm", "Meeting", calendar.date(byAdding: .day, value: 1, to: nextWeek)!, "15:00-16:00"),
    timed("Reunião terça da semana que vem às 10h", "Reunião", calendar.date(byAdding: .day, value: 1, to: nextWeek)!, "10:00-11:00"),
]

var failures = 0
for expected in expectations {
    let draft = EventDraft(typed: expected.typed, on: expected.selected, now: expected.typedAt, calendar: calendar)
    guard draft != expected.draft else { continue }
    failures += 1
    let show = { (draft: EventDraft) in
        "\"\(draft.title)\" \(text(draft.start, "EEE MMM d H:mm")) to \(text(draft.end, "EEE MMM d H:mm"))\(draft.isAllDay ? ", all day" : "")" }
    print("FAIL  \(expected.typed)\n  got       \(show(draft))\n  expected  \(show(expected.draft))")
}
print("\(expectations.count - failures) of \(expectations.count) typed events read correctly on \(text(now, "MMMM d"))")
exit(failures == 0 ? 0 : 1)
