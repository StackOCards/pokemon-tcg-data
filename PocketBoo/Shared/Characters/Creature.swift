import Foundation

/// The six original PocketBoo species. Art lives in `Generated/SpriteData.swift`
/// (built by tools/sprites/build_sprites.py).
enum CreatureSpecies: String, Codable, CaseIterable, Identifiable, Sendable {
    case bun, bloop, mochi, boo, pip, sprout

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bun: return "Bun"
        case .bloop: return "Bloop"
        case .mochi: return "Mochi"
        case .boo: return "Boo"
        case .pip: return "Pip"
        case .sprout: return "Sprout"
        }
    }

    var personality: String {
        switch self {
        case .bun: return "Gentle · Sleepy · Affectionate"
        case .bloop: return "Silly · Expressive · Playful"
        case .mochi: return "Cozy · Cuddly · Relaxed"
        case .boo: return "Mischievous · Playful · Mysterious"
        case .pip: return "Energetic · Curious · Cheerful"
        case .sprout: return "Calm · Gentle · Nature-loving"
        }
    }

    var tagline: String {
        switch self {
        case .bun: return "A tiny round bun with floppy ears."
        case .bloop: return "A squishy little blob of joy."
        case .mochi: return "Soft as a marshmallow, twice as sweet."
        case .boo: return "A tiny ghost who floats beside you."
        case .pip: return "A pocket-sized bird with big plans."
        case .sprout: return "A little plant friend with a happy leaf."
        }
    }

    var defaultColor: CreatureColor {
        switch self {
        case .bun: return .rose
        case .bloop: return .sky
        case .mochi: return .vanilla
        case .boo: return .lilac
        case .pip: return .butter
        case .sprout: return .mint
        }
    }
}

/// Color variants — applied as a palette swap so every species keeps its
/// exact silhouette and face.
enum CreatureColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case vanilla, rose, peach, butter, mint, sky, lilac, peony, lily

    var id: String { rawValue }

    var displayName: String { SpriteData.variants[rawValue]?.name ?? rawValue.capitalized }
    var bodyHex: String { SpriteData.variants[rawValue]?.body ?? "FFFFFF" }
}

/// A person's persistent creature identity. Wearable data never changes this.
struct CreatureIdentity: Codable, Equatable, Hashable, Sendable {
    var species: CreatureSpecies
    var color: CreatureColor
    var name: String

    init(species: CreatureSpecies, color: CreatureColor? = nil, name: String? = nil) {
        self.species = species
        self.color = color ?? species.defaultColor
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = trimmed.isEmpty ? species.displayName : String(trimmed.prefix(24))
    }

    static let `default` = CreatureIdentity(species: .bun)
}
