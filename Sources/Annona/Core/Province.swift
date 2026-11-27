import Foundation

/// 全国 31 个省级行政区，按七大地理分区组织。
///
/// ## 为什么不按拼音索引
///
/// soyoujia 的省市页用 A–Z 拼音索引，那是**网页**的做法：一屏能铺开 400 多个链接，
/// 扫读成本低。桌面端的下拉菜单一次只显示十几项，用拼音索引反而要求用户先默念
/// 「山东 → shan → S」，多一步心智转换。
///
/// 按大区分组符合中文用户的常识定位：找山东会先想「华东」。
///
/// ## 为什么没有市级
///
/// 实测 `soyoujia.cn/guangzhou` 返回空页面——**该站没有城市级油价**，只有省级。
/// 这与另一条更根本的事实一致：成品油零售限价由各省发改委发布，省内各市执行同一价格，
/// 城市之间的差异只来自个别站点的促销，没有可用的公开数据。
///
/// 所以「选省」不是简化，而是这个数据的真实粒度。
enum Province {

    struct Region: Identifiable, Sendable {
        let name: String
        let provinces: [String]
        var id: String { name }
    }

    /// 七大地理分区，合计恰好 31 个省级行政区
    static let regions: [Region] = [
        Region(name: "华北", provinces: ["北京", "天津", "河北", "山西", "内蒙古"]),
        Region(name: "东北", provinces: ["辽宁", "吉林", "黑龙江"]),
        Region(name: "华东", provinces: ["上海", "江苏", "浙江", "安徽", "福建", "江西", "山东"]),
        Region(name: "华中", provinces: ["河南", "湖北", "湖南"]),
        Region(name: "华南", provinces: ["广东", "广西", "海南"]),
        Region(name: "西南", provinces: ["重庆", "四川", "贵州", "云南", "西藏"]),
        Region(name: "西北", provinces: ["陕西", "甘肃", "青海", "宁夏", "新疆"])
    ]

    static let all: [String] = regions.flatMap(\.provinces)

    /// 省份所在大区；用于在菜单里给当前项加注（如「上海 · 华东」）
    static func regionName(of province: String) -> String? {
        regions.first { $0.provinces.contains(province) }?.name
    }

    static func isValid(_ name: String) -> Bool {
        all.contains(name)
    }
}
