import Testing

@testable import Hana

@Suite("Search contract")
struct HanimeSearchContractTests {
    @Test("tag catalog uses current site keys and Chinese labels")
    func currentTagKeys() {
        let options = HanimeSearchOptionCatalog.tagSections.flatMap(\.options)
        let valuesByTitle = Dictionary(
            options.compactMap { option in
                option.value.map { (option.title, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        #expect(valuesByTitle["同人作品"] == "同人作品")
        #expect(valuesByTitle["Furry"] == "福瑞")
        #expect(valuesByTitle["丸子头"] == "丸子頭")
        #expect(valuesByTitle["哥特萝莉塔"] == "哥德")
        #expect(valuesByTitle["背后位"] == "背後位")
        #expect(valuesByTitle["颜面骑乘"] == "顏面騎乘")
        #expect(valuesByTitle["雷火剑"] == nil)
    }

    @Test("2026-12 site filter sync: 4K tag, new tags, preview genre, sort order")
    func december2026FilterSync() {
        let tagValues = Set(HanimeSearchOptionCatalog.tagSections.flatMap(\.options).compactMap(\.value))
        #expect(tagValues.contains("4K"))
        #expect(!tagValues.contains("1080p"))
        #expect(tagValues.isSuperset(of: ["大屁股", "黑屌", "體育倉庫", "看護手交", "臀浪"]))

        #expect(HanimeSearchOptionCatalog.genres.last?.value == "新番預告")
        #expect(HanimeSearchOptionCatalog.sortOptions.suffix(2).compactMap(\.value) == ["時長最長", "他們在看"])
    }

    @Test("detail tags and endpoints send catalog search keys")
    func tagRequestValues() {
        #expect(HanimeSearchOptionCatalog.tagSearchKey(matching: "丸子头") == "丸子頭")
        #expect(HanimeSearchOptionCatalog.tagSearchKey(matching: "哥特萝莉塔") == "哥德")

        let endpoint = HanaEndpoint.search(
            criteria: HanimeSearchCriteria(tags: ["丸子頭", "哥德"]),
            page: 3
        )
        #expect(endpoint.queryItems.first { $0.name == "page" }?.value == "3")
        #expect(
            endpoint.queryItems
                .filter { $0.name == "tags[]" }
                .compactMap(\.value) == ["丸子頭", "哥德"]
        )
    }
}
