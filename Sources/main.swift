// Resonance prototype entry point (the diagnostics).
import Foundation
let args = CommandLine.arguments
if args.count > 1 && args[1] == "--version" {
    print("Resonance 0.1.0-proto")
} else {
    print("Resonance: prototype ready")
}
