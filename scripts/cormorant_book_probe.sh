#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

DEFAULT_EMMY_ENV="/Volumes/GitHubDeveloper/_Experiments/__SCMUtilsTemp/emmy-main/src/emmy/env.cljc"
DEFAULT_SNIPPETS="$REPO_ROOT/scripts/book_snippets_fcm.json"
DEFAULT_REPORT="$REPO_ROOT/reports/cormorant_book_probe_report.txt"

EMMY_ENV_PATH="$DEFAULT_EMMY_ENV"
SNIPPETS_PATH="$DEFAULT_SNIPPETS"
REPORT_PATH="$DEFAULT_REPORT"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --emmy-env)
      EMMY_ENV_PATH="$2"
      shift 2
      ;;
    --snippets)
      SNIPPETS_PATH="$2"
      shift 2
      ;;
    --output)
      REPORT_PATH="$2"
      shift 2
      ;;
    --help|-h)
      echo "Usage: $0 [--emmy-env /path/to/env.cljc] [--snippets /path/to/snippets.json] [--output /path/to/report.txt]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--emmy-env /path/to/env.cljc] [--snippets /path/to/snippets.json] [--output /path/to/report.txt]" >&2
      exit 2
      ;;
  esac
done

if [[ ! -f "$EMMY_ENV_PATH" ]]; then
  echo "Emmy env file not found: $EMMY_ENV_PATH" >&2
  exit 2
fi

if [[ ! -f "$SNIPPETS_PATH" ]]; then
  echo "Snippet catalog not found: $SNIPPETS_PATH" >&2
  exit 2
fi

TMP_DIR="$(mktemp -d /tmp/cormorant_book_probe.XXXXXX)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

cat > "$TMP_DIR/Package.swift" <<EOF
// swift-tools-version: 6.3
import PackageDescription

let package = Package(
  name: "CormorantBookProbe",
  platforms: [.macOS(.v14)],
  dependencies: [
    .package(path: "$REPO_ROOT")
  ],
  targets: [
    .executableTarget(
      name: "CormorantBookProbe",
      dependencies: ["Cormorant"]
    )
  ]
)
EOF

mkdir -p "$TMP_DIR/Sources/CormorantBookProbe"
cat > "$TMP_DIR/Sources/CormorantBookProbe/main.swift" <<'EOF'
import Foundation
import Cormorant

struct ProbeCase: Codable {
    let book: String
    let chapter: String
    let label: String
    let variant: String
    let source: String
    let note: String?
    let setup: [String]
    let loadRawEmmyEnv: Bool
    let form: String
}

@MainActor
func performProbe(emmyEnvPath: String, snippetsPath: String) -> Int32 {
    let decoder = JSONDecoder()
    let snippetsURL = URL(fileURLWithPath: snippetsPath)
    let emmyURL = URL(fileURLWithPath: emmyEnvPath)

    let cases: [ProbeCase]
    do {
        let data = try Data(contentsOf: snippetsURL)
        cases = try decoder.decode([ProbeCase].self, from: data)
    } catch {
        print("FATAL: unable to decode snippet catalog: \(error.localizedDescription)")
        return 2
    }

    let rawEmmyEnv = try? String(contentsOf: emmyURL, encoding: .utf8)

    func describe(_ value: Value, with interpreter: Interpreter) -> String {
        switch interpreter.describe(form: value) {
        case .Just(let text):
            return text
        case .Error(let error):
            return "describe-error: \(error)"
        }
    }

    @discardableResult
    func runForm(
        interpreter: Interpreter,
        step: String,
        form: String
    ) -> Bool {
        print("STEP: \(step)")
        print("FORM: \(form.prefix(220))")

        let result = interpreter.evaluate(form: form)
        switch result {
        case .Success(let value):
            print("OK: \(describe(value, with: interpreter))")
            return true
        case .ReadFailure(let error):
            print("READ-FAIL: \(error)")
            return false
        case .EvalFailure(let error):
            print("EVAL-FAIL: \(error)")
            return false
        }
    }

    var baselineFailures = 0
    let baselineInterpreter = Interpreter()
    print("BASELINE: reader and raw emmy.env smoke tests")
    if !runForm(interpreter: baselineInterpreter, step: "sanity", form: "(+ 1 2)") {
        baselineFailures += 1
    }
    if !runForm(
        interpreter: baselineInterpreter,
        step: "reader-discard",
        form: "(read-string \"#_\\\"SPDX-License-Identifier: GPL-3.0\\\" :ok\")"
    ) {
        baselineFailures += 1
    }
    if !runForm(
        interpreter: baselineInterpreter,
        step: "reader-conditional",
        form: "(read-string \"#?(:clj 1 :cljs 2)\")"
    ) {
        baselineFailures += 1
    }
    if !runForm(
        interpreter: baselineInterpreter,
        step: "ns-form",
        form: "(read-string \"(ns emmy.env)\")"
    ) {
        baselineFailures += 1
    }
    if let rawEmmyEnv {
        if !runForm(
            interpreter: baselineInterpreter,
            step: "raw-emmy-env",
            form: "(do\n\(rawEmmyEnv)\n)"
        ) {
            baselineFailures += 1
        }
    } else {
        print("STEP: raw-emmy-env")
        print("READ-FAIL: unable to read \(emmyEnvPath)")
        baselineFailures += 1
    }
    print("---")

    var caseFailures = 0

    for probe in cases {
        print("CASE: \(probe.book) \(probe.chapter) \(probe.label) [\(probe.variant)]")
        print("SOURCE: \(probe.source)")
        if let note = probe.note {
            print("NOTE: \(note)")
        }

        let interpreter = Interpreter()

        if probe.loadRawEmmyEnv {
            guard let rawEmmyEnv else {
                print("SETUP-FAIL: unable to read raw emmy.env from \(emmyEnvPath)")
                print("---")
                caseFailures += 1
                continue
            }
            if !runForm(
                interpreter: interpreter,
                step: "setup raw-emmy-env",
                form: "(do\n\(rawEmmyEnv)\n)"
            ) {
                print("STOPPED-AT-SETUP: raw-emmy-env")
                print("---")
                caseFailures += 1
                continue
            }
        }

        var setupFailed = false
        for (index, setupForm) in probe.setup.enumerated() {
            if !runForm(
                interpreter: interpreter,
                step: "setup[\(index + 1)]",
                form: setupForm
            ) {
                print("STOPPED-AT-SETUP: \(index + 1)")
                print("---")
                caseFailures += 1
                setupFailed = true
                break
            }
        }

        if setupFailed {
            continue
        }

        if !runForm(interpreter: interpreter, step: "probe", form: probe.form) {
            caseFailures += 1
        }
        print("---")
    }

    print("SUMMARY: \(baselineFailures) baseline failure(s), \(caseFailures) book case failure(s), \(cases.count) case(s) total")
    return baselineFailures == 0 && caseFailures == 0 ? 0 : 1
}

let emmyEnvPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
let snippetsPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""

Task { @MainActor in
    let exitCode = performProbe(emmyEnvPath: emmyEnvPath, snippetsPath: snippetsPath)
    exit(exitCode)
}

RunLoop.main.run()
EOF

mkdir -p "$(dirname "$REPORT_PATH")"

{
  echo "Cormorant Book Probe"
  echo "Date: $(date -u +"%Y-%m-%d %H:%M:%S UTC")"
  echo "Cormorant checkout: $REPO_ROOT"
  echo "Emmy env path: $EMMY_ENV_PATH"
  echo "Snippet catalog: $SNIPPETS_PATH"
  echo
  (
    cd "$TMP_DIR"
    swift run -c release CormorantBookProbe "$EMMY_ENV_PATH" "$SNIPPETS_PATH"
  )
} | tee "$REPORT_PATH"

echo
echo "Wrote report: $REPORT_PATH"
