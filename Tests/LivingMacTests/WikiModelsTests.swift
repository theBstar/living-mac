import XCTest
@testable import LivingMacCore

final class WikiModelsTests: XCTestCase {
    func testWikiLandingDecode() throws {
        let json = """
        {
            "summary": {
                "summary": "Numen aggregates org context.",
                "feature_count": 4,
                "prd_count": 12,
                "generated_at": "2026-05-01T00:00:00Z"
            },
            "features": [
                {
                    "id": "f1",
                    "title": "Living PRD",
                    "slug": "living-prd",
                    "description": "Synthesized product wiki",
                    "domain_group": "Context",
                    "status": "active",
                    "is_manual": false,
                    "prd_count": 3
                }
            ],
            "domain_groups": ["Context", "Agents"],
            "stats": {
                "total_features": 4,
                "active": 3,
                "planned": 1,
                "manual_edits": 0,
                "concept_count": 7
            }
        }
        """.data(using: .utf8)!

        let landing = try JSONDecoder().decode(WikiLanding.self, from: json)
        XCTAssertEqual(landing.summary.featureCount, 4)
        XCTAssertEqual(landing.features.count, 1)
        XCTAssertEqual(landing.features[0].slug, "living-prd")
        XCTAssertEqual(landing.features[0].prdCount, 3)
        XCTAssertEqual(landing.domainGroups, ["Context", "Agents"])
        XCTAssertEqual(landing.stats.conceptCount, 7)
    }

    func testWikiFeatureDetailDecodeWithEmptyOptionals() throws {
        let json = """
        {
            "id": "f1",
            "title": "Living PRD",
            "slug": "living-prd",
            "description": "",
            "summary": "",
            "domain_group": "",
            "status": "active",
            "is_manual": false,
            "prd_references": [],
            "concepts": [],
            "related_features": [],
            "implementation": {"people": [], "tasks": [], "prs": []},
            "prd_count": 0,
            "generated_at": null,
            "updated_at": null
        }
        """.data(using: .utf8)!

        let detail = try JSONDecoder().decode(WikiFeatureDetail.self, from: json)
        XCTAssertEqual(detail.title, "Living PRD")
        XCTAssertTrue(detail.prdReferences.isEmpty)
        XCTAssertNil(detail.generatedAt)
    }

    func testOrgListDecode() throws {
        let json = """
        {"items": [{"id": "11111111-1111-1111-1111-111111111111", "name": "Acme", "slug": "acme"}]}
        """.data(using: .utf8)!
        let page = try JSONDecoder().decode(OrgListPage.self, from: json)
        XCTAssertEqual(page.items.first?.slug, "acme")
    }
}
