import Foundation

/// Which Mori someone is with, as other people's phones can draw it: a species ("tori"), or a bred baby as its shape and
/// its color ("tori+sia"). Kept in `profiles.hero` (30 characters at most); older builds only know plain species ids
/// and show 모리 for a baby, as before.
struct MoriHero: Hashable {
    let species: Species
    /// A baby's color: the species of parent B.
    var color: Species? = nil

    static let mori = MoriHero(species: Species.find("mori") ?? Species.all[0])

    init(species: Species, color: Species? = nil) {
        self.species = species
        self.color = color
    }

    /// Nil when there is nothing, or a species this build does not know.
    init?(tag: String?) {
        guard let parts = tag?.split(separator: "+", maxSplits: 1), let first = parts.first,
              let species = Species.find(String(first)) else { return nil }
        self.init(species: species, color: parts.count > 1 ? Species.find(String(parts[1])) : nil)
    }

    init?(_ floater: Floater?) {
        switch floater {
        case .friend(let friend):
            guard let species = friend.character else { return nil }
            self.init(species: species)
        case .baby(let baby):
            guard let mother = baby.mother else { return nil }
            self.init(species: mother, color: baby.father)
        case nil: return nil
        }
    }

    var tag: String { color.map { "\(species.id)+\($0.id)" } ?? species.id }
}

/// Tells the server which Mori floats on my camera, so friends see that one on their map. Only for people who already
/// have an account: looking at the map never makes one.
@MainActor
enum HeroShare {
    private static let sentKey = "sharedHero"

    static func sync() async {
        guard SupabaseConfig.isConfigured, let me = await SupabaseClient.shared.currentUserID else { return }
        let raw = UserDefaults.standard.string(forKey: "companion") ?? ""
        let babies = BreedStore.shared.breeds
        // Woken in the background before the friends or babies are read: wait, rather than send whoever comes first.
        guard raw.isEmpty || Floater.resolve(raw, friends: FriendStore.shared.friends, babies: babies) != nil else { return }
        guard let hero = MoriHero(Floater.current(raw, babies: babies)) else { return }
        let mark = "\(me):\(hero.tag)"
        guard UserDefaults.standard.string(forKey: sentKey) != mark else { return }
        do {
            try await SupabaseClient.shared.update("profiles?id=eq.\(me)", ["hero": hero.tag])
            UserDefaults.standard.set(mark, forKey: sentKey)
        } catch {
            // Tried again with the next state.
        }
    }
}
