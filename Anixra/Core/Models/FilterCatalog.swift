import Foundation

/// Reference filter & moderation catalogs sourced from Anixart 11 BETA 3 (`arrays.xml`)
/// and verified `FilterRequest` sort codes (`DOCS_API.md` §3).
enum FilterCatalog {
    struct SortOption: Identifiable, Hashable, Sendable {
        let id: Int
        let title: String
    }

    struct GenreGroup: Identifiable, Hashable, Sendable {
        var id: String { title }
        let title: String
        let genres: [String]
    }

    static let countries: [String] = [
        "Япония",
        "Китай",
        "Южная Корея",
    ]

    static let sources: [String] = [
        "Оригинал",
        "Манга",
        "Веб-манга",
        "Енкома",
        "Ранобэ",
        "Новелла",
        "Веб-новелла",
        "Игра",
        "Визуальная новелла",
        "Карточная игра",
        "Книга",
        "Книга с картинками",
        "Музыка",
        "Радио",
        "Более одного",
        "Другое",
    ]

    static let studios: [String] = [
        "A-1 Pictures", "A.C.G.T", "ACTAS, Inc", "ACiD FiLM", "AIC A.S.T.A",
        "AIC PLUS", "AIC Spirits", "AIC", "Animac", "ANIMATE", "Aniplex",
        "ARMS", "Artland", "ARTMIC Studios", "Asahi Production", "Asia-Do",
        "ASHI", "Asread", "Asmik Ace", "Aubeck", "BM Entertainment",
        "Bandai Visua", "Barnum Studio", "Bee Train", "BeSTACK",
        "Blender Foundation", "Bones", "Brains Base", "Bridge",
        "Cinema Citrus", "Chaos Project", "Cherry Lips", "David Production",
        "Daume", "Doumu", "Dax International", "DLE INC", "Digital Frontier",
        "Digital Works", "Diomedea", "DIRECTIONS Inc", "Dogakobo", "Dofus",
        "Encourage Films", "Feel", "Fifth Avenue", "Five Ways", "Fuji TV",
        "Foursome", "GRAM Studio", "G&G Entertainment", "Gainax", "GANSIS",
        "Gathering", "Gonzino", "Gonzo", "GoHands", "Green Bunny", "Group TAC",
        "Hal Film Maker", "Hasbro Studios", "h.m.p", "Himajin",
        "Hoods Entertainment", "Idea Factory", "J.C.Staff", "KANSAI",
        "Kaname Production", "Kitty Films", "Knack", "Kokusai Eigasha",
        "KSS (студия)", "Kyoto Animation", "Lemon Heart", "LMD",
        "Madhouse Studios", "Magic Bus", "Manglobe Inc.", "Manpuku Jinja",
        "MAPPA", "Milky", "Minamimachi Bugyosho", "Media Blasters",
        "Mook Animation", "Moonrock", "MOVIC", "Mushi Productions",
        "Natural High", "Nippon Animation", "Nomad", "Lerche", "OB Planning",
        "Office AO", "Ordet", "Oriental Light and Magic", "OLM Inc.",
        "P.A. Works", "Palm Studio", "Pastel", "Phoenix Entertainment",
        "Picture Magic", "Pink", "Pink Pineapple", "Planet", "Plum", "PPM",
        "Primastea", "Production I.G", "Project No.9", "Radix", "Rikuentai",
        "Robot", "Satelight", "Seven", "Seven Arcs", "Shaft", "Silver Link",
        "Shinei Animation", "Shogakukan Music & Digital Entertainment",
        "Soft on Demand", "Starchild Records", "Studio 9 Maiami",
        "Studio Tulip", "Studio 4°C", "Studio e.go!", "Studio A.P.P.P",
        "Studio Barcelona", "Studio Blanc", "Studio Comet", "Studio Deen",
        "Studio Fantasia", "Studio Flag", "Studio Gallop", "Studio Ghibli",
        "Studio Guts", "Studio Gokumi", "Studio Rikka", "Studio Hibari",
        "Studio Junio", "Studio Khara", "Studio Live", "Studio Matrix",
        "Studio Pierrot", "Studio Egg", "Sunrise", "Synergy SP",
        "Synergy Japan", "Tatsunoko Production", "Tele-Cartoon Japan",
        "Telecom Animation Film", "Tezuka Productions", "The Answer Studio",
        "TMS", "TNK", "Toei Animation", "Tokyo Kids", "TYO Animations",
        "Transarts", "Triangle Staff", "Trinet Entertainment", "Ufotable",
        "Vega Entertainment", "Victor Entertainment", "Viewworks",
        "White Fox", "Wonder Farm", "XEBEC-M2", "Xebec", "Yumeta Company",
        "Zexcs", "Zuiyo Eizo", "8bit",
    ]

    static let sortOptions: [SortOption] = [
        SortOption(id: 0, title: "По дате добавления ▼"),
        SortOption(id: 4, title: "По дате добавления ▲"),
        SortOption(id: 1, title: "По рейтингу ▼"),
        SortOption(id: 5, title: "По рейтингу ▲"),
        SortOption(id: 2, title: "По годам ▼"),
        SortOption(id: 6, title: "По годам ▲"),
        SortOption(id: 3, title: "По популярности ▼"),
        SortOption(id: 7, title: "По популярности ▲"),
    ]

    static func sortLabel(for value: Int) -> String {
        sortOptions.first(where: { $0.id == value })?.title ?? "По дате добавления ▼"
    }

    static let genreGroups: [GenreGroup] = [
        GenreGroup(
            title: "Основные",
            genres: [
                "авангард", "гурман", "драма", "комедия", "повседневность",
                "приключения", "романтика", "сверхъестественное", "спорт",
                "тайна", "триллер", "ужасы", "фантастика", "фэнтези",
                "экшен", "эротика", "этти",
            ]
        ),
        GenreGroup(
            title: "Аудитория",
            genres: [
                "детское", "дзёсей", "сэйнэн", "сёдзё", "сёдзё-ай",
                "сёнен", "сёнен-ай",
            ]
        ),
        GenreGroup(
            title: "Тематика",
            genres: [
                "CGDCT", "антропоморфизм", "боевые искусства", "вампиры",
                "взрослые персонажи", "видеоигры", "военное", "выживание",
                "гарем", "гонки", "городское фэнтези", "гэг-юмор",
                "детектив", "жестокость", "забота о детях", "злодейка",
                "игра с высокими ставками", "идолы (жен.)", "идолы (муж.)",
                "изобразительное искусство", "исполнительское искусство",
                "исторический", "исэкай", "иясикэй", "командный спорт",
                "космос", "кроссдрессинг", "культура отаку",
                "любовный многоугольник", "магическая смена пола",
                "махо-сёдзё", "медицина", "меха", "мифология", "музыка",
                "образовательное", "организованная преступность", "пародия",
                "питомцы", "психологическое", "путешествие во времени",
                "работа", "реверс-гарем", "романтический подтекст",
                "самураи", "спортивные единоборства", "стратегические игры",
                "супер сила", "удостоено наград", "хулиганы", "школа",
                "шоу-бизнес",
            ]
        ),
    ]

    static let commentReportReasons: [String] = [
        "Спам",
        "Оскорбление",
        "Призыв к травле",
        "Спойлер",
        "Другое",
    ]
}
