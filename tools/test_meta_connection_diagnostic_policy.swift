import Foundation

@main
struct MetaConnectionDiagnosticPolicyTest {
    static func main() {
        let tests: [(String, Bool, Bool, Bool, Bool?, MetaConnectionDiagnosticPolicy.Result?)] = [
            ("registration has priority", false, true, true, true, .appNotRegistered),
            ("unknown is distinct from disconnected", true, false, false, true, .connectionUnknown),
            ("disconnected glasses are reported", true, true, false, false, .glassesNotConnected),
            ("missing permission is reported", true, true, true, false, .cameraPermissionRequired),
            ("ready connection proceeds to the frame test", true, true, true, true, nil),
            ("ready connection permits permission lookup", true, true, true, nil, nil),
        ]

        for (name, registered, connectionKnown, glassesConnected, permissionGranted, expected) in tests {
            let actual = MetaConnectionDiagnosticPolicy.preflight(
                registered: registered,
                connectionKnown: connectionKnown,
                glassesConnected: glassesConnected,
                cameraPermissionGranted: permissionGranted
            )
            guard actual == expected else {
                fatalError("\(name): expected \(String(describing: expected)), got \(String(describing: actual))")
            }
        }

        let permissionTests: [(String, Bool, Bool, MetaConnectionDiagnosticPolicy.Result?)] = [
            ("permission query failure is unavailable", false, false, .unavailable),
            ("denied camera access is distinct from query failure", true, false, .cameraPermissionRequired),
            ("granted camera access proceeds to streaming", true, true, nil),
        ]
        for (name, querySucceeded, granted, expected) in permissionTests {
            let actual = MetaConnectionDiagnosticPolicy.cameraPermissionResult(
                querySucceeded: querySucceeded,
                granted: granted
            )
            guard actual == expected else {
                fatalError("\(name): expected \(String(describing: expected)), got \(String(describing: actual))")
            }
        }

        print("PASS: \(tests.count) preflight + \(permissionTests.count) permission cases")
    }
}
