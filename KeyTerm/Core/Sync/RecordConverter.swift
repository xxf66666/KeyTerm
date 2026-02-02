//
//  RecordConverter.swift
//  KeyTerm
//
//  Created by xxf on 2026/2/2.
//

// ============================================================================
// RecordConverter — CKRecord 与本地模型之间的双向转换器
//
// 职责：
//   1. 将本地领域模型（Host、HostGroup、HostTag、Identity、Snippet）转换为 CKRecord
//   2. 将 CKRecord 转换回本地领域模型
//   3. 归档/恢复 CKRecord 的系统字段（recordID、change tag 等）
//
// 字段映射说明：
//   - 本地模型的 `id`（UUID）作为 CKRecord 的 `recordName`
//   - CKRecord 的 recordType 使用 "KT" 前缀（KTHost、KTHostGroup 等）
//   - 数组类型字段（如 tags）通过 JSON 编码为字符串存储
//   - 布尔值通过 NSNumber（0/1）存储（CloudKit 不直接支持 Bool）
//   - 可选的 UUID 引用（如 groupId、identityId）以字符串形式存储
//   - Identity 的 keyPathBookmark 是设备相关的，不参与同步
//
// 系统字段归档：
//   - CKRecord 的系统字段包含 recordID、change tag、creationDate 等
//   - 推送前恢复系统字段可避免创建新记录，实现"更新已有记录"
//   - 使用 NSKeyedArchiver/NSKeyedUnarchiver 进行序列化
//
// 线程安全：
//   - 标记 Sendable，所有方法都是纯函数（无共享可变状态），可安全并发调用
//
// 关联组件：
//   - SyncEngine：调用本转换器进行模型与 CKRecord 的互转
//   - CloudKitManager：提供 zoneID 用于创建 CKRecord.ID
// ============================================================================

import CloudKit
import Foundation
import GRDB

/// CKRecord 与本地领域模型之间的双向转换器。
///
/// 负责在 iCloud 同步过程中将本地 GRDB 模型转换为 CKRecord（推送），
/// 以及将 CKRecord 转换为本地模型（拉取）。
///
/// CKRecord 字段映射规则：
/// - UUID → `recordName`（作为记录唯一标识）
/// - `[String]` 数组 → JSON 字符串
/// - `Bool` → `NSNumber`（0 或 1）
/// - 可选 `UUID` → 可选 `String`
///
/// - Note: 标记 `Sendable`，所有方法均为纯函数，线程安全
struct RecordConverter: Sendable {

    /// 目标 Zone 的 ID，用于创建 CKRecord.ID
    private let zoneID: CKRecordZone.ID

    /// 初始化转换器。
    ///
    /// - Parameter zoneID: CloudKit 自定义 Zone 的 ID，所有记录都将创建在此 Zone 内
    init(zoneID: CKRecordZone.ID) {
        self.zoneID = zoneID
    }

    // MARK: - Host 转换

    /// 将 Host 领域模型转换为 CKRecord。
    ///
    /// 字段映射：
    /// - `id` → recordName（UUID 字符串）
    /// - `alias` → "alias"（主机别名）
    /// - `hostname` → "hostname"（主机地址）
    /// - `user` → "user"（SSH 用户名）
    /// - `port` → "port"（NSNumber，SSH 端口号）
    /// - `groupId` → "groupId"（所属分组 UUID 字符串，可选）
    /// - `tags` → "tags"（JSON 编码的标签数组字符串）
    /// - `notes` → "notes"（备注，可选）
    /// - `isFavorite` → "isFavorite"（NSNumber，0 或 1）
    /// - `proxyJump` → "proxyJump"（跳板机配置，可选）
    /// - `identityId` → "identityId"（关联的 Identity UUID 字符串，可选）
    /// - `extraOptions` → "extraOptions"（额外 SSH 选项，可选）
    /// - `iconName` → "iconName"（图标名称，可选）
    /// - `createdAt` → "createdAt"（创建时间）
    /// - `updatedAt` → "updatedAt"（更新时间）
    /// - `lastConnectedAt` → "lastConnectedAt"（上次连接时间，可选）
    /// - `lastStatus` → "lastStatus"（上次连接状态的 rawValue，可选）
    ///
    /// - Parameters:
    ///   - host: 本地 Host 模型
    ///   - existingSystemFields: 之前保存的 CKRecord 系统字段数据（用于更新已有记录），首次创建时传 nil
    /// - Returns: 填充了所有字段的 CKRecord
    func toCKRecord(_ host: Host, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHost", id: host.id.uuidString, systemFields: existingSystemFields)
        record["alias"] = host.alias
        record["hostname"] = host.hostname
        record["user"] = host.user
        record["port"] = host.port as NSNumber
        record["groupId"] = host.groupId?.uuidString
        record["tags"] = encodeJSON(host.tags)
        record["notes"] = host.notes
        record["isFavorite"] = host.isFavorite ? 1 : 0
        record["proxyJump"] = host.proxyJump
        record["identityId"] = host.identityId?.uuidString
        record["extraOptions"] = host.extraOptions
        record["iconName"] = host.iconName
        record["createdAt"] = host.createdAt
        record["updatedAt"] = host.updatedAt
        record["lastConnectedAt"] = host.lastConnectedAt
        record["lastStatus"] = host.lastStatus?.rawValue
        return record
    }

    /// 从 CKRecord 转换为 Host 领域模型。
    ///
    /// 对每个字段进行安全解包，缺失字段使用默认值：
    /// - 字符串字段默认为空字符串
    /// - 端口默认为 22
    /// - 布尔值默认为 false
    /// - 日期默认为当前时间
    /// - 可选字段默认为 nil
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Returns: 转换后的 Host 模型
    func toHost(from record: CKRecord) -> Host {
        Host(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            alias: record["alias"] as? String ?? "",
            hostname: record["hostname"] as? String ?? "",
            user: record["user"] as? String,
            port: (record["port"] as? NSNumber)?.intValue ?? 22,
            groupId: (record["groupId"] as? String).flatMap { UUID(uuidString: $0) },
            tags: decodeJSON(record["tags"] as? String),
            notes: record["notes"] as? String,
            isFavorite: (record["isFavorite"] as? NSNumber)?.boolValue ?? false,
            proxyJump: record["proxyJump"] as? String,
            identityId: (record["identityId"] as? String).flatMap { UUID(uuidString: $0) },
            extraOptions: record["extraOptions"] as? String,
            iconName: record["iconName"] as? String,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date(),
            lastConnectedAt: record["lastConnectedAt"] as? Date,
            lastStatus: (record["lastStatus"] as? String).flatMap { Host.ConnectionStatus(rawValue: $0) }
        )
    }

    // MARK: - HostGroup 转换

    /// 将 HostGroup 领域模型转换为 CKRecord。
    ///
    /// 字段映射：
    /// - `id` → recordName（UUID 字符串）
    /// - `name` → "name"（分组名称）
    /// - `icon` → "icon"（图标标识，可选）
    /// - `order` → "order"（NSNumber，排序序号）
    /// - `createdAt` → "createdAt"（创建时间）
    ///
    /// - Parameters:
    ///   - group: 本地 HostGroup 模型
    ///   - existingSystemFields: 已有的系统字段数据，更新时传入以保留 change tag
    /// - Returns: 填充了所有字段的 CKRecord
    func toCKRecord(_ group: HostGroup, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHostGroup", id: group.id.uuidString, systemFields: existingSystemFields)
        record["name"] = group.name
        record["icon"] = group.icon
        record["order"] = group.order as NSNumber
        record["createdAt"] = group.createdAt
        return record
    }

    /// 从 CKRecord 转换为 HostGroup 领域模型。
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Returns: 转换后的 HostGroup 模型
    func toHostGroup(from record: CKRecord) -> HostGroup {
        HostGroup(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            name: record["name"] as? String ?? "",
            icon: record["icon"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date()
        )
    }

    // MARK: - HostTag 转换

    /// 将 HostTag 领域模型转换为 CKRecord。
    ///
    /// 字段映射：
    /// - `id` → recordName（UUID 字符串）
    /// - `name` → "name"（标签名称）
    /// - `colorHex` → "colorHex"（十六进制颜色值，可选）
    /// - `order` → "order"（NSNumber，排序序号）
    /// - `createdAt` → "createdAt"（创建时间）
    ///
    /// - Parameters:
    ///   - tag: 本地 HostTag 模型
    ///   - existingSystemFields: 已有的系统字段数据
    /// - Returns: 填充了所有字段的 CKRecord
    func toCKRecord(_ tag: HostTag, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTHostTag", id: tag.id.uuidString, systemFields: existingSystemFields)
        record["name"] = tag.name
        record["colorHex"] = tag.colorHex
        record["order"] = tag.order as NSNumber
        record["createdAt"] = tag.createdAt
        return record
    }

    /// 从 CKRecord 转换为 HostTag 领域模型。
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Returns: 转换后的 HostTag 模型
    func toHostTag(from record: CKRecord) -> HostTag {
        HostTag(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            name: record["name"] as? String ?? "",
            colorHex: record["colorHex"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date()
        )
    }

    // MARK: - Identity 转换

    /// 将 Identity 领域模型转换为 CKRecord。
    ///
    /// 字段映射：
    /// - `id` → recordName（UUID 字符串）
    /// - `type` → "type"（身份类型的 rawValue，如 "password"、"keyfile"）
    /// - `keyDisplayName` → "keyDisplayName"（密钥文件显示名称，可选）
    /// - `keychainRef` → "keychainRef"（Keychain 引用，可选）
    /// - `createdAt` → "createdAt"（创建时间）
    /// - `updatedAt` → "updatedAt"（更新时间）
    ///
    /// - Note: `keyPathBookmark` 是设备相关的 security-scoped bookmark，不参与同步。
    ///         在其他设备上需要用户重新选择密钥文件。
    ///
    /// - Parameters:
    ///   - identity: 本地 Identity 模型
    ///   - existingSystemFields: 已有的系统字段数据
    /// - Returns: 填充了所有字段的 CKRecord
    func toCKRecord(_ identity: Identity, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTIdentity", id: identity.id.uuidString, systemFields: existingSystemFields)
        record["type"] = identity.type.rawValue
        // keyPathBookmark 是设备相关的 security-scoped bookmark，不同步
        record["keyDisplayName"] = identity.keyDisplayName
        record["keychainRef"] = identity.keychainRef
        record["createdAt"] = identity.createdAt
        record["updatedAt"] = identity.updatedAt
        return record
    }

    /// 从 CKRecord 转换为 Identity 领域模型。
    ///
    /// - Note: `keyPathBookmark` 始终为 nil，因为 security-scoped bookmark 是设备相关的，
    ///         无法跨设备使用。用户需要在新设备上重新选择密钥文件。
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Returns: 转换后的 Identity 模型（keyPathBookmark 为 nil）
    func toIdentity(from record: CKRecord) -> Identity {
        Identity(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            type: Identity.IdentityType(rawValue: record["type"] as? String ?? "") ?? .password,
            keyPathBookmark: nil, // 设备相关，必须在当前设备重新选择
            keyDisplayName: record["keyDisplayName"] as? String,
            keychainRef: record["keychainRef"] as? String,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date()
        )
    }

    // MARK: - Snippet 转换

    /// 将 Snippet 领域模型转换为 CKRecord。
    ///
    /// 字段映射：
    /// - `id` → recordName（UUID 字符串）
    /// - `title` → "title"（片段标题）
    /// - `body` → "body"（片段内容/命令）
    /// - `tags` → "tags"（JSON 编码的标签数组字符串）
    /// - `folder` → "folder"（所属文件夹，可选）
    /// - `order` → "order"（NSNumber，排序序号）
    /// - `createdAt` → "createdAt"（创建时间）
    /// - `updatedAt` → "updatedAt"（更新时间）
    /// - `lastUsedAt` → "lastUsedAt"（上次使用时间，可选）
    ///
    /// - Parameters:
    ///   - snippet: 本地 Snippet 模型
    ///   - existingSystemFields: 已有的系统字段数据
    /// - Returns: 填充了所有字段的 CKRecord
    func toCKRecord(_ snippet: Snippet, existingSystemFields: Data? = nil) -> CKRecord {
        let record = restoreOrCreate(type: "KTSnippet", id: snippet.id.uuidString, systemFields: existingSystemFields)
        record["title"] = snippet.title
        record["body"] = snippet.body
        record["tags"] = encodeJSON(snippet.tags)
        record["folder"] = snippet.folder
        record["order"] = snippet.order as NSNumber
        record["createdAt"] = snippet.createdAt
        record["updatedAt"] = snippet.updatedAt
        record["lastUsedAt"] = snippet.lastUsedAt
        return record
    }

    /// 从 CKRecord 转换为 Snippet 领域模型。
    ///
    /// - Parameter record: 从 CloudKit 拉取的 CKRecord
    /// - Returns: 转换后的 Snippet 模型
    func toSnippet(from record: CKRecord) -> Snippet {
        Snippet(
            id: UUID(uuidString: record.recordID.recordName) ?? UUID(),
            title: record["title"] as? String ?? "",
            body: record["body"] as? String ?? "",
            tags: decodeJSON(record["tags"] as? String),
            folder: record["folder"] as? String,
            order: (record["order"] as? NSNumber)?.intValue ?? 0,
            createdAt: record["createdAt"] as? Date ?? Date(),
            updatedAt: record["updatedAt"] as? Date ?? Date(),
            lastUsedAt: record["lastUsedAt"] as? Date
        )
    }

    // MARK: - 系统字段归档

    /// 将 CKRecord 的系统字段归档为 Data。
    ///
    /// 系统字段包括 recordID、recordType、change tag、creationDate、modificationDate 等。
    /// 归档后保存在本地数据库的 `ckRecordSystemFields` 列中。
    ///
    /// 下次推送同一条记录时，通过 `restoreOrCreate()` 恢复这些系统字段，
    /// CloudKit 就能识别这是对已有记录的更新（而非新建），并正确进行冲突检测。
    ///
    /// - Parameter record: 需要归档系统字段的 CKRecord
    /// - Returns: 序列化后的系统字段 Data
    func archiveSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    // MARK: - 私有辅助方法

    /// 从归档数据恢复 CKRecord，或创建一条新的 CKRecord。
    ///
    /// 如果提供了 systemFields 数据且解码成功，返回恢复的 CKRecord（保留 change tag）。
    /// 否则创建一条全新的 CKRecord（首次推送时的情况）。
    ///
    /// - Parameters:
    ///   - type: CKRecord 的 recordType（如 "KTHost"）
    ///   - id: 记录的 UUID 字符串，作为 recordName
    ///   - systemFields: 之前归档的系统字段数据，可选
    /// - Returns: 恢复的或新创建的 CKRecord
    private func restoreOrCreate(type: String, id: String, systemFields: Data?) -> CKRecord {
        // 尝试从归档数据恢复 CKRecord（保留 change tag 等系统字段）
        if let data = systemFields,
           let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) {
            unarchiver.requiresSecureCoding = true
            if let record = CKRecord(coder: unarchiver) {
                unarchiver.finishDecoding()
                return record
            }
            unarchiver.finishDecoding()
        }

        // 无法恢复则创建新的 CKRecord
        let recordID = CKRecord.ID(recordName: id, zoneID: zoneID)
        return CKRecord(recordType: type, recordID: recordID)
    }

    /// 将字符串数组编码为 JSON 字符串。
    ///
    /// CloudKit 不直接支持 `[String]` 数组类型的自定义字段，
    /// 因此将其序列化为 JSON 字符串存储。
    ///
    /// - Parameter array: 要编码的字符串数组
    /// - Returns: JSON 字符串，编码失败时返回 "[]"
    private func encodeJSON(_ array: [String]) -> String {
        (try? JSONEncoder().encode(array)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// 将 JSON 字符串解码为字符串数组。
    ///
    /// - Parameter string: JSON 格式的字符串，可选
    /// - Returns: 解码后的字符串数组，解码失败或输入为 nil 时返回空数组
    private func decodeJSON(_ string: String?) -> [String] {
        guard let data = string?.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }
}
