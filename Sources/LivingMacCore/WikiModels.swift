// Codable mirrors of numen.team's product-wiki API
// (src/prd/wiki_router.py response models). This is the "Living PRD" surface
// the Mac app renders natively — the wiki synthesizes ingested PRDs into
// features + concepts + cross-references, which is what we want to show.

import Foundation

public struct OrgSummary: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let slug: String

    public init(id: String, name: String, slug: String) {
        self.id = id
        self.name = name
        self.slug = slug
    }
}

public struct OrgListPage: Codable, Equatable, Sendable {
    public let items: [OrgSummary]
}

public struct WikiProductSummary: Codable, Equatable, Sendable {
    public let summary: String
    public let featureCount: Int
    public let prdCount: Int
    public let generatedAt: String?

    enum CodingKeys: String, CodingKey {
        case summary
        case featureCount = "feature_count"
        case prdCount = "prd_count"
        case generatedAt = "generated_at"
    }
}

public struct WikiStats: Codable, Equatable, Sendable {
    public let totalFeatures: Int
    public let active: Int
    public let planned: Int
    public let manualEdits: Int
    public let conceptCount: Int

    enum CodingKeys: String, CodingKey {
        case totalFeatures = "total_features"
        case active
        case planned
        case manualEdits = "manual_edits"
        case conceptCount = "concept_count"
    }
}

public struct WikiFeatureBrief: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let slug: String
    public let description: String
    public let domainGroup: String
    public let status: String
    public let isManual: Bool
    public let prdCount: Int

    enum CodingKeys: String, CodingKey {
        case id, title, slug, description, status
        case domainGroup = "domain_group"
        case isManual = "is_manual"
        case prdCount = "prd_count"
    }

    public init(
        id: String,
        title: String,
        slug: String,
        description: String = "",
        domainGroup: String = "",
        status: String = "active",
        isManual: Bool = false,
        prdCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.description = description
        self.domainGroup = domainGroup
        self.status = status
        self.isManual = isManual
        self.prdCount = prdCount
    }
}

public struct WikiLanding: Codable, Equatable, Sendable {
    public let summary: WikiProductSummary
    public let features: [WikiFeatureBrief]
    public let domainGroups: [String]
    public let stats: WikiStats

    enum CodingKeys: String, CodingKey {
        case summary, features, stats
        case domainGroups = "domain_groups"
    }
}

public struct WikiPrdReference: Codable, Equatable, Sendable {
    public let entityId: String
    public let prdTitle: String
    public let sectionSlugs: [String]
    public let confidence: String

    enum CodingKeys: String, CodingKey {
        case entityId = "entity_id"
        case prdTitle = "prd_title"
        case sectionSlugs = "section_slugs"
        case confidence
    }
}

public struct WikiConceptBrief: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let term: String
    public let slug: String
}

public struct WikiImplementation: Codable, Equatable, Sendable {
    public let people: [[String: AnyCodable]]
    public let tasks: [[String: AnyCodable]]
    public let prs: [[String: AnyCodable]]

    public init(
        people: [[String: AnyCodable]] = [],
        tasks: [[String: AnyCodable]] = [],
        prs: [[String: AnyCodable]] = []
    ) {
        self.people = people
        self.tasks = tasks
        self.prs = prs
    }
}

public struct WikiFeatureDetail: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let slug: String
    public let description: String
    public let summary: String
    public let domainGroup: String
    public let status: String
    public let isManual: Bool
    public let prdReferences: [WikiPrdReference]
    public let concepts: [WikiConceptBrief]
    public let relatedFeatures: [WikiFeatureBrief]
    public let implementation: WikiImplementation
    public let prdCount: Int
    public let generatedAt: String?
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, slug, description, summary, status, concepts, implementation
        case domainGroup = "domain_group"
        case isManual = "is_manual"
        case prdReferences = "prd_references"
        case relatedFeatures = "related_features"
        case prdCount = "prd_count"
        case generatedAt = "generated_at"
        case updatedAt = "updated_at"
    }
}

public struct WikiConceptDetail: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let term: String
    public let slug: String
    public let definition: String
    public let prdReferences: [WikiPrdReference]
    public let features: [WikiFeatureBrief]
    public let generatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, term, slug, definition, features
        case prdReferences = "prd_references"
        case generatedAt = "generated_at"
    }
}

public struct WikiGenerateResult: Codable, Equatable, Sendable {
    public let generated: Bool
    public let message: String
    public let summary: WikiProductSummary?

    enum CodingKeys: String, CodingKey {
        case generated, message, summary
    }
}
