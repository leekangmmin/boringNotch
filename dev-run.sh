#!/bin/zsh
# ─────────────────────────────────────────────────────────────────────────────
# dev-run.sh  —  boringNotch 자동 빌드 & 재시작
# 사용법: ./dev-run.sh
#   Swift 소스나 프로젝트 파일이 바뀌면 자동으로 재빌드 후 앱을 재시작합니다.
# ─────────────────────────────────────────────────────────────────────────────

PROJECT="/Users/igangmin/Downloads/boringNotch-mainn/boringNotch.xcodeproj"
SCHEME="boringNotch"
BUILD_DIR="/Users/igangmin/Library/Developer/Xcode/DerivedData/boringNotch-dtrtetjofjijtmehjhwdyahiangg/Build/Products/Debug"
APP_NAME="LeeGangMin.app"
APP_PATH="$BUILD_DIR/$APP_NAME"
BUNDLE_ID="theboringteam.boringnotch"
SRC_DIR="/Users/igangmin/Downloads/boringNotch-mainn/boringNotch"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RESET='\033[0m'

build_and_launch() {
    echo ""
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo "${YELLOW}  빌드 시작...${RESET}"
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"

    BUILD_OUTPUT=$(xcodebuild \
        -project "$PROJECT" \
        -scheme "$SCHEME" \
        -destination 'platform=macOS' \
        -configuration Debug \
        build 2>&1)

    if echo "$BUILD_OUTPUT" | grep -q "BUILD SUCCEEDED"; then
        echo "${GREEN}  ✓ 빌드 성공${RESET}"

        # 실행 중인 앱 종료
        if pgrep -f "$APP_NAME" > /dev/null 2>&1; then
            echo "${YELLOW}  → 기존 앱 종료 중...${RESET}"
            pkill -f "$APP_NAME" 2>/dev/null
            sleep 0.5
        fi

        # 새 버전 실행
        echo "${GREEN}  → 앱 실행 중...${RESET}"
        open "$APP_PATH"
        echo "${GREEN}  ✓ 실행 완료 — 변경사항 감시 재개${RESET}"
    else
        echo "${RED}  ✗ 빌드 실패${RESET}"
        echo "$BUILD_OUTPUT" | grep -E "error:|warning:" | head -20
    fi
}

# 첫 실행: 빌드 후 시작
build_and_launch

echo ""
echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo "${YELLOW}  파일 감시 시작 — Swift 파일 저장 시 자동 재빌드${RESET}"
echo "${YELLOW}  종료: Ctrl+C${RESET}"
echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"

# 변경 감지 → 재빌드 (0.5초 디바운스로 연속 저장 처리)
LAST_BUILD=0

fswatch -0 --latency 0.5 \
    --include '\.swift$' \
    --include '\.pbxproj$' \
    --exclude '\.build' \
    --exclude 'DerivedData' \
    "$SRC_DIR" \
    "$PROJECT/project.pbxproj" \
| while IFS= read -r -d '' changed_file; do
    NOW=$(date +%s)
    # 마지막 빌드로부터 2초 이상 지났을 때만 재빌드 (연속 이벤트 무시)
    if (( NOW - LAST_BUILD >= 2 )); then
        LAST_BUILD=$NOW
        echo ""
        echo "${YELLOW}  변경 감지: $(basename "$changed_file")${RESET}"
        build_and_launch
    fi
done
