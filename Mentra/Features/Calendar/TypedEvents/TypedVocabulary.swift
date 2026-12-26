enum TypedVocabulary {
    private static func phrases(_ list: String...) -> [[String]] { list.map { $0.split(separator: " ").map(String.init) } }

    static let links: Set = [
        "a", "about", "and", "at", "by", "for", "from", "in", "near", "of", "on", "or", "the", "to", "until", "till", "with", "without",
        "à", "às", "ao", "aos", "as", "ate", "com", "da", "das", "de", "do", "dos", "e", "em", "entre", "na", "nas", "no", "nos",
        "o", "os", "ou",
        "para", "pela", "pelas", "pelo", "por", "pra", "pro", "que", "se", "sem", "sobre",
        "con", "del", "el", "en", "la", "las", "los", "sin", "y", "c/", "p/", "s/", "w/", "before", "after", "antes", "depois", "apos", "@",
    ]
    static let temporal: Set = Set(weekdays.keys).union(shortWeekdays.keys).union(months.keys).union(partNames.keys).union([
        "day", "next", "this", "today", "tomorrow", "tmrw", "tmr", "tonight", "yesterday", "amanha", "dia", "dias", "hj", "hoje", "ontem",
        "proxima", "proximo", "hoy", "manana", "cedo", "tarde",
    ])
}

extension TypedVocabulary {
    static let allDay = phrases("all day", "o dia todo", "o dia inteiro", "dia todo", "dia inteiro", "todo el dia")
    static let delays = phrases("in", "daqui a", "daqui", "dentro de", "em", "en")
    static let counts = [
        "a": 1, "an": 1, "um": 1, "un": 1, "dois": 2, "quinze": 15, "vinte": 20, "trinta": 30, "fifteen": 15, "twenty": 20, "thirty": 30,
    ]
    static let halfHours = phrases("half an hour", "half hour", "meia hora", "media hora")
    static let andAHalf = phrases("and a half", "e meia", "y media")
    static let beforeALength: Set = ["ayunas", "cada", "each", "every", "fasting", "jejum"]
    static let beforeAnotherLength: Set = ["after", "antes", "arrive", "before", "chegar", "depois", "early", "em", "late"]
    static let minutes: Set = ["min", "mins", "minute", "minutes", "minuto", "minutos"]
    static let hours: Set = ["h", "hs", "hr", "hrs", "hour", "hours", "hora", "horas"]
    static let wordsForHours: Set = ["hour", "hours", "hora", "horas"]
    static let days: Set = ["day", "days", "dia", "dias"]
    static let weeks: Set = ["week", "weeks", "semana", "semanas"]
    static let wordsForMonths: Set = ["month", "months", "mes", "meses"]
    static let lengthLinks = phrases("for", "during", "of", "de", "por", "durante")
}

extension TypedVocabulary {
    static let noon = phrases("noon", "midday", "meio - dia", "meio dia", "meiodia", "mediodia")
    static let midnight = phrases("midnight", "meia - noite", "meia noite", "medianoche")
    static let hourWords = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "uma": 1, "duas": 2, "tres": 3, "quatro": 4, "cinco": 5, "seis": 6, "sete": 7, "oito": 8, "nove": 9, "dez": 10, "onze": 11, "doze": 12,
        "una": 1, "dos": 2, "cuatro": 4, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12,
    ]
    static let minutesBeforeAnHour = [
        (30, phrases("half past")), (15, phrases("quarter past", "quarter after")),
        (-5, phrases("5 pras", "5 para as", "cinco pras", "cinco para as")),
        (-10, phrases("10 pras", "10 para as", "dez pras", "dez para as")),
        (-15, phrases("quarter to", "15 pras", "15 para as", "quinze pras", "quinze para as")),
        (-20, phrases("20 pras", "20 para as", "vinte pras", "vinte para as")),
    ]
    static let minutesAfterAnHour = [
        (30, phrases("e meia", "e trinta", "y media")), (45, phrases("e quarenta e cinco")), (15, phrases("e quinze", "y cuarto")),
        (20, phrases("e vinte", "y veinte")), (40, phrases("e quarenta")), (10, phrases("e dez", "y diez")), (-15, phrases("menos cuarto")),
    ]
    static let hourLinks: Set = ["about", "after", "around", "at", "before", "by", "from", "till", "until", "as", "ate", "das", "pelas"]
    static let clockLinks = phrases(
        "about", "after", "around", "at", "before", "between", "by", "from", "till", "until", "@", "~",
        "a partir", "por volta", "la pelas", "ate o", "ate a", "ate", "à", "às", "as", "ao", "antes", "apos", "da", "das", "de", "depois",
        "desde", "do", "entre", "logo", "para", "pelas", "umas",
        "a las", "a la", "al", "sobre las", "las")
    static let beforeALabel: Set = [
        "andar", "ap", "apto", "aula", "bloco", "cap", "capitulo", "casa", "ep", "episodio", "fase", "grupo", "linha", "mesa", "numero",
        "parcela", "parte", "portao", "quarto", "sala", "turma", "voo",
        "chapter", "episode", "flight", "floor", "gate", "lesson", "level", "line", "part", "room", "sprint", "step", "table", "unit", "week",
    ]
    static let until: Set = ["-", "–", "—", "to", "till", "until", "a", "à", "às", "as", "ao", "ate"]
    static let afterAnHour: Set = hours.union(["am", "pm", "%"])

    static let partsOfDay: [(PartOfDay, [[String]])] = [
        (.dawn, phrases("de madrugada", "na madrugada")),
        (.lateMorning, phrases("no fim da manha", "no final da manha")),
        (.morning, phrases(
            "in the morning", "this morning", "de manha cedo", "de manha", "pela manha", "na manha", "na parte da manha", "da parte da manha", "periodo da manha",
            "esta manha", "esta manana", "por la manana", "en la manana", "a la manana")),
        (.earlyAfternoon, phrases("no inicio da tarde", "no comeco da tarde", "early afternoon")),
        (.lateAfternoon, phrases("no fim da tarde", "no final da tarde", "ao fim da tarde", "ao final da tarde", "late afternoon")),
        (.afternoon, phrases("in the afternoon", "this afternoon", "à tarde", "de tarde", "pela tarde", "na parte da tarde", "da parte da tarde", "periodo da tarde",
                             "por la tarde", "en la tarde", "a la tarde", "esta tarde")),
        (.evening, phrases("in the evening", "this evening", "at night", "à noite", "de noite", "esta noite",
                           "por la noche", "en la noche", "a la noche", "esta noche")),
    ]
    static let partsAfterADay: [(PartOfDay, [[String]])] = [
        (.lateMorning, phrases("fim da manha", "final da manha")), (.lateAfternoon, phrases("fim da tarde", "final da tarde")),
        (.earlyAfternoon, phrases("inicio da tarde", "comeco da tarde")),
        (.morning, phrases("morning", "am", "manha", "cedo", "da manha")), (.afternoon, phrases("afternoon", "pm", "a tarde", "da tarde", "tarde")),
        (.evening, phrases("evening", "night", "a noite", "da noite", "noite", "noche")),
    ]
    static let partsAfterAnHour: [(PartOfDay, [[String]])] = [
        (.dawn, phrases("da madrugada", "de la madrugada")), (.morning, phrases("da manha", "de la manana")),
        (.afternoon, phrases("da tarde", "de la tarde")), (.evening, phrases("da noite", "de la noche")),
    ]
    static let partLinks = phrases("logo", "no")
    static let partNames: [String: PartOfDay] = [
        "madrugada": .dawn, "morning": .morning, "manha": .morning, "afternoon": .afternoon,
        "evening": .evening, "night": .evening, "noite": .evening, "noche": .evening,
    ]
    static let meals: [(minute: Int, phrases: [[String]])] = [
        (9 * 60, phrases("breakfast", "cafe da manha", "pequeno - almoco", "desayuno")), (11 * 60, phrases("brunch")),
        (12 * 60, phrases("lunch", "lunchtime", "almoco", "hora de almoco", "hora do almoco", "almuerzo")),
        (16 * 60, phrases("cafe da tarde", "cha da tarde")), (18 * 60, phrases("happy hour")),
        (19 * 60, phrases("dinner", "supper", "jantar", "janta", "cena")),
    ]
    static let usualHours = [
        "acordar": 6, "despertar": 6, "levantar": 6, "wake": 6, "alarm": 6, "alarme": 6, "correr": 7, "corrida": 7, "run": 7, "hike": 7, "trilha": 7,
        "voo": 8, "trem": 8, "comboio": 8, "onibus": 8, "flight": 8, "vuelo": 8, "aeroporto": 8, "airport": 8, "uber": 8,
        "movie": 20, "movies": 20, "cinema": 20, "filme": 20, "concert": 20, "show": 20, "teatro": 20, "theater": 20, "theatre": 20, "balada": 21,
        "bar": 20, "karaoke": 20, "poker": 20, "trivia": 19, "drinks": 20, "date": 19, "party": 20, "festa": 20, "pizza": 20,
    ]
    static let beforeAnotherEvent: Set = [
        "after", "before", "for", "of", "the", "antes", "ao", "da", "das", "de", "depois", "do", "dos", "para", "pra", "pro", "del",
    ]
}

extension TypedVocabulary {
    static let relativeDays: [(offset: Int, phrases: [[String]])] = [
        (2, phrases("day after tomorrow", "depois de amanha", "pasado manana")), (0, phrases("today", "tonight", "hoje", "hj", "hoy")),
        (1, phrases("tomorrow", "tmrw", "tmr", "amanha", "manana")), (-1, phrases("yesterday", "ontem", "ayer")),
    ]
    static let nextWeek = phrases("next week", "semana que vem", "proxima semana", "para a semana", "semana que viene")
    static let nextWeekend = phrases(
        "next weekend", "fim de semana que vem", "final de semana que vem", "proximo fim de semana", "proximo final de semana",
        "fin de semana que viene")
    static let weekend = phrases("this weekend", "the weekend", "weekend", "fim de semana", "final de semana", "fds", "fin de semana")
    static let nextMonth = phrases("next month", "mes que vem", "proximo mes", "mes que viene")
    static let comingUp = phrases("que vem", "que viene", "proxima", "proximo")
    static let untilDay: Set = ["-", "–", "—", "through", "till", "to", "until", "a", "à", "ao", "al", "ate"]
    static let dayLinks = phrases(
        "before", "between", "by", "for", "from", "next", "of", "on", "the", "this", "till", "to", "until",
        "para o", "para a", "ate o", "ate a", "a partir", "antes", "entre os", "entre",
        "ao", "ate", "da", "de", "desde", "do", "em", "esta", "este", "essa", "esse", "na", "nessa", "nesse", "nesta", "neste",
        "no", "para", "pra", "pro",
        "proxima", "proximo", "del", "el", "en", "la")
    static let ordinals: Set = ["st", "nd", "rd", "th", "o", "a", "º", "ª", "°"]

    static let weekdays = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        "domingo": 1, "segunda": 2, "terca": 3, "quarta": 4, "quinta": 5, "sexta": 6, "sabado": 7,
        "lunes": 2, "martes": 3, "miercoles": 4, "jueves": 5, "viernes": 6,
    ]
    static let pluralWeekdays: Set = [
        "sundays", "mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays",
        "domingos", "segundas", "tercas", "quartas", "quintas", "sextas", "sabados",
    ]
    static let shortWeekdays = [
        "sun": 1, "mon": 2, "tue": 3, "tues": 3, "wed": 4, "weds": 4, "thu": 5, "thur": 5, "thurs": 5, "fri": 6, "sat": 7,
        "dom": 1, "seg": 2, "ter": 3, "qua": 4, "qui": 5, "sex": 6, "sab": 7,
        "lun": 2, "mie": 4, "jue": 5, "vie": 6,
    ]
    static let shortWeekdaysThatAreWords: Set = ["dom", "sat", "sex", "sun", "ter"]
    static let ordinalWeekdays: Set = ["segunda", "quarta", "quinta", "sexta"]
    static let countedNouns: Set = [
        "chamada", "classe", "divisao", "dose", "dosis", "edicao", "entrevista", "etapa", "fase", "instancia", "lingua", "mao", "metade",
        "opcao", "opiniao", "parcela", "parte", "prestacao", "rodada", "serie", "temporada", "tentativa", "turma", "vez", "via", "votacao",
        "anniversary", "annual", "avenue", "ave", "birthday", "bug", "chapter", "draft", "edition", "episode", "floor", "grade", "grader", "graders",
        "page", "period", "quarter", "round", "row", "season", "street", "time",
    ]
    static let streets: Set = ["av", "avenida", "alameda", "largo", "ponte", "praca", "r", "rua", "travessa", "calle", "plaza"]
    static let weekdaySuffixes: Set = ["feira", "feiras"]
    static let beforeEveryWeekday: Set = ["cada", "each", "every", "los", "toda", "todas", "todo", "todos"]
    static let beforeAWeekday: Set = [
        "by", "each", "every", "next", "on", "this", "until", "ate", "cada", "esta", "este", "nessa", "nesse", "nesta", "neste",
        "proxima", "proximo", "toda", "todas",
    ]

    static let englishMonths = [
        "january": 1, "february": 2, "march": 3, "april": 4, "may": 5, "june": 6, "july": 7, "august": 8, "september": 9,
        "october": 10, "november": 11, "december": 12,
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12,
    ]
    static let months = englishMonths.merging([
        "janeiro": 1, "fevereiro": 2, "marco": 3, "abril": 4, "maio": 5, "junho": 6, "julho": 7, "agosto": 8, "setembro": 9,
        "outubro": 10, "novembro": 11, "dezembro": 12,
        "fev": 2, "abr": 4, "mai": 5, "ago": 8, "set": 9, "out": 10, "dez": 12,
        "enero": 1, "febrero": 2, "marzo": 3, "mayo": 5, "junio": 6, "julio": 7, "septiembre": 9, "octubre": 10, "noviembre": 11,
        "diciembre": 12, "ene": 1, "dic": 12,
    ]) { english, _ in english }
    static let monthsThatAreWords: Set = ["ago", "dic", "out", "set"]
}
