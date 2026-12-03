import Foundation

/// Persists a user-defined song order on top of the natural Music library order.
///
/// Only persistent IDs are stored: the library stays the single source of truth
/// for the songs themselves. This keeps the saved order valid when the library
/// changes — songs that were removed are dropped, and songs that appear later go
/// back to the position the library gives them.
struct SongOrderStore {
    private static let defaultKey = "org.macwave.elysia.songOrder"

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = SongOrderStore.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    /// The saved order, or `nil` when the library order is in effect.
    var savedIDs: [String]? {
        guard let ids = defaults.stringArray(forKey: key), !ids.isEmpty else { return nil }
        return ids
    }

    var isCustomized: Bool { savedIDs != nil }

    func save(_ songs: [Song]) {
        defaults.set(songs.map(\.id), forKey: key)
    }

    /// Drops the saved order so the natural library order applies again.
    func reset() {
        defaults.removeObject(forKey: key)
    }

    /// Applies the saved order to a freshly fetched library listing.
    ///
    /// 具体的补位规则见 `SongOrderMerge.apply(_:to:)`：保存的顺序里没有的曲目会回到
    /// 资料库给它的位置，而不是被丢到列表末尾。
    func apply(to librarySongs: [Song]) -> [Song] {
        guard let savedIDs else { return librarySongs }
        return SongOrderMerge.apply(savedIDs, to: librarySongs)
    }
}

/// 把一份「曲目 ID 顺序表」套用到一份曲目列表上。
///
/// 自定义顺序与随机播放共用这一处规则：表里有的曲目按表排；表里没有的曲目放回
/// 资料库给它的位置——紧跟在「它前面最近的一首表内曲目」之后，排在所有表内曲目
/// 之前的则放在最前。列表末尾不是资料库给新歌的位置，把新歌堆在那里会让「下一首」
/// 跳过资料库里实际夹在中间的那首。
enum SongOrderMerge {
    static func apply(_ order: [String], to songs: [Song]) -> [Song] {
        var byID: [String: Song] = [:]
        byID.reserveCapacity(songs.count)
        for song in songs where byID[song.id] == nil {
            byID[song.id] = song
        }
        let orderSet = Set(order)

        // 表里列出的曲目，按表的顺序；已从资料库移除的自然被丢掉
        var seen = Set<String>()
        var listed: [Song] = []
        for id in order where seen.insert(id).inserted {
            if let song = byID[id] { listed.append(song) }
        }
        // 表与资料库已经对不上时，直接退回资料库顺序
        guard !listed.isEmpty else { return songs }

        var arrivals: [String: [Song]] = [:]
        var leading: [Song] = []
        var anchor: String? = nil
        for song in songs {
            if orderSet.contains(song.id) {
                anchor = song.id
            } else if let previousAnchor = anchor {
                arrivals[previousAnchor, default: []].append(song)
            } else {
                leading.append(song)
            }
        }

        var result = leading
        result.reserveCapacity(songs.count)
        for song in listed {
            result.append(song)
            result.append(contentsOf: arrivals[song.id] ?? [])
        }
        return result
    }
}

// MARK: - 随机播放

/// 随机播放的曲目表：开启时把当前列表整张排成随机顺序，之后一律照这张表播放。
///
/// 所以它不是「每首播完再随机挑一首」——那样每次都要重新抽签，上一首会抽到别的歌，
/// 曲末接管与手动「下一首」也可能给出不同的结果。排定一张表之后，上一首就是表上的
/// 前一首，整轮播放的顺序固定、可回看。
struct ShuffleTable: Equatable {
    /// 生成这张表用的种子，便于事后复现同一张表
    let seed: UInt64
    /// 排定的曲目 ID 顺序
    let ids: [String]

    func apply(to songs: [Song]) -> [Song] {
        SongOrderMerge.apply(ids, to: songs)
    }
}

enum ShuffleOrder {
    /// 自带的生成器（SplitMix64）：同一颗种子永远得到同一张表，也不会去动系统全局
    /// 随机源，因此结果只由这张表自己决定，便于核对。
    struct Generator: RandomNumberGenerator {
        private var state: UInt64

        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// 洗牌（Fisher–Yates）：每首都出现且只出现一次。
    static func shuffledIDs(_ ids: [String], seed: UInt64) -> [String] {
        guard ids.count > 1 else { return ids }
        var generator = Generator(seed: seed)
        var result = ids
        for i in stride(from: result.count - 1, to: 0, by: -1) {
            let j = Int.random(in: 0...i, using: &generator)
            result.swapAt(i, j)
        }
        return result
    }

    /// 为一份曲目列表生成一张新表。
    static func makeTable(
        from songs: [Song],
        seed: UInt64 = UInt64.random(in: UInt64.min...UInt64.max)
    ) -> ShuffleTable {
        ShuffleTable(seed: seed, ids: shuffledIDs(songs.map(\.id), seed: seed))
    }
}

/// Pure reordering maths, kept apart from the view so it can be exercised on its own.
enum SongReorder {
    /// Moves `draggedID` into `slot`, where slots are the gaps between songs:
    /// slot 0 sits above the first song and slot `songs.count` below the last.
    static func moving(_ draggedID: String, toSlot slot: Int, in songs: [Song]) -> [Song] {
        guard let from = songs.firstIndex(where: { $0.id == draggedID }) else { return songs }

        var result = songs
        let dragged = result.remove(at: from)
        // Removing the dragged song shifts every later gap up by one.
        let clamped = max(0, min(slot, songs.count))
        let adjusted = clamped > from ? clamped - 1 : clamped
        result.insert(dragged, at: max(0, min(adjusted, result.count)))
        return result
    }

    /// The slot a drag of `draggedID` should land in.
    ///
    /// Judged purely by the dragged card's centre line: the card lands in the gap
    /// it is hovering, i.e. however many row centres sit above its centre. Dropping
    /// between the centres of rows 2 and 3 therefore inserts between rows 2 and 3.
    ///
    /// Ties go to the row above: a centre line that has not passed a row's centre
    /// is treated as resting above that row.
    static func slot(forDraggedCentreY y: CGFloat, rowCentres: [CGFloat]) -> Int {
        rowCentres.filter { $0 < y }.count
    }

    /// Where the pointer sat inside the row when the drag began.
    static func grabOffset(pointerStartY: CGFloat, rowMinY: CGFloat) -> CGFloat {
        pointerStartY - rowMinY
    }

    /// Top of the floating drag card, in the container's coordinate space.
    ///
    /// Derived from the pointer alone rather than from a measured row frame: a
    /// measured frame can disagree with the pointer's coordinate space by a
    /// constant, which would shift the card away from the cursor for the whole
    /// drag even though the drop logic (which only compares frames with each
    /// other) stays correct.
    static func dragCardTop(pointerY: CGFloat, grabOffsetY: CGFloat, containerMinY: CGFloat) -> CGFloat {
        pointerY - grabOffsetY - containerMinY
    }
}
