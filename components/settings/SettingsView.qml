import QtQuick

// Shared navigation state for the plugin settings pages. Search result
// filtering is layered on top of this state in the search work unit.
QtObject {
    id: view

    property string pluginId: ""
    property string current: "general"
    property string query: ""
    property bool compact: false
    // True after opening a search result: show only that result until navigation.
    property bool revealSingle: false
    property string litKey: ""
    property int litCount: 0

    readonly property bool filtering: query.trim() !== ""
    property var entries: []
    property var hits: ({})
    property var counts: ({})
    property var firsts: ({})
    property var firstResult: null
    readonly property bool hasResults: firstResult !== null

    onQueryChanged: updateSearch()
    onEntriesChanged: updateSearch()

    property var categories: [
        { id: "general", icon: "tune", name: "General", help: "Everyday transition behavior" },
        { id: "effects", icon: "auto_awesome_motion", name: "Effects", help: "Choose and tune transitions" },
        { id: "drawing", icon: "draw", name: "Drawing & AI", help: "Drawing reveal, models and cache" },
        { id: "downloads", icon: "download", name: "Downloads & Video", help: "Wallpaper sources and video optimization" },
        { id: "wallpaper-engine", icon: "sports_esports", name: "Wallpaper Engine", help: "Workshop, scenes and playback" },
        { id: "power", icon: "battery_saver", name: "Power", help: "Automatic power and performance profiles" }
    ]

    function info(categoryId) {
        for (let i = 0; i < categories.length; i++) {
            if (categories[i].id === categoryId)
                return categories[i];
        }
        return categories[0];
    }

    function open(categoryId, key) {
        if (!info(categoryId) || info(categoryId).id !== categoryId)
            return;
        query = "";
        current = categoryId;
        revealSingle = !!key;
        litKey = key || "";
        if (key)
            litCount++;
    }

    function pick(categoryId) {
        if (filtering && firsts[categoryId])
            open(categoryId, firsts[categoryId].id);
        else
            open(categoryId, "");
    }

    function clearQuery() {
        query = "";
        revealSingle = false;
        litKey = "";
    }

    function registerPage(page) {
        if (!page || typeof page.collectSearchEntries !== "function")
            return;
        const rest = entries.filter(entry => entry.category !== page.category);
        entries = rest.concat(page.collectSearchEntries());
    }

    function openFirst() {
        if (!firstResult)
            return;
        open(firstResult.category, firstResult.id);
    }

    function updateSearch() {
        const terms = String(query || "").toLowerCase().trim().split(/\s+/).filter(term => term !== "");
        if (terms.length > 0) {
            revealSingle = false;
            litKey = "";
        }
        const nextHits = {};
        const nextCounts = {};
        const nextFirsts = {};
        let nextFirst = null;

        if (terms.length === 0) {
            hits = nextHits;
            counts = nextCounts;
            firsts = nextFirsts;
            firstResult = null;
            return;
        }

        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            const category = info(entry.category);
            const haystack = [
                entry.id,
                entry.label,
                entry.help,
                entry.keywords,
                category.name,
                category.help
            ].join(" ").toLowerCase();
            let matches = true;
            for (let j = 0; j < terms.length; j++) {
                if (haystack.indexOf(terms[j]) === -1) {
                    matches = false;
                    break;
                }
            }
            if (!matches)
                continue;

            nextHits[String(entry.id)] = true;
            nextCounts[entry.category] = (nextCounts[entry.category] || 0) + 1;
            if (!nextFirsts[entry.category])
                nextFirsts[entry.category] = entry;
            if (!nextFirst)
                nextFirst = entry;
        }

        hits = nextHits;
        counts = nextCounts;
        firsts = nextFirsts;
        firstResult = nextFirst;
    }
}