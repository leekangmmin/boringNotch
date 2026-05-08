#!/usr/bin/env zsh
# watch-build.sh — 소스 변경 시 자동 빌드 + 앱 재시작
# 사용법: ./watch-build.sh

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$PROJECT_DIR/boringNotch.xcodeproj"
SCHEME="boringNotch"
APP_NAME="LeeGangMin"
INSTALL_PATH="/Applications/${APP_NAME}.app"
LOG="/tmp/watch_build.log"
LOCK="/tmp/watch_build.lock"

# 색상
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

build_and_reload() {
    # 동시에 여러 변경이 감지돼도 한 번만 빌드
    [[ -f "$LOCK" ]] && return
    touch "$LOCK"

    echo ""
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo "${YELLOW}🔨 변경 감지 → 빌드 시작: $(date '+%H:%M:%S')${NC}"

    xcodebuild \
        -project "$PROJECT" \
        -scheme "$SCHEME" \
        -configuration Debug \
        -destination 'platform=macOS,arch=arm64' \
        > "$LOG" 2>&1

    rc=$?
    rm -f "$LOCK"

    if [[ $rc -eq 0 ]]; then
        # 경고/오류 없는지 한 줄 요약
        warnings=$(grep -c "warning:" "$LOG" 2>/dev/null || echo 0)
        echo "${GREEN}✅ 빌드 성공 (경고 ${warnings}개) — 앱 재시작 중...${NC}"

        # 실행 중인 앱 종료
        pkill -f "${APP_NAME}" 2>/dev/null || true
        sleep 0.5

        # 최신 빌드 복사
        BUILT_APP=$(find ~/Library/Developer/Xcode/DerivedData/boringNotch-*/Build/Products/Debug/${APP_NAME}.app -maxdepth 0 2>/dev/null | head -1)
        if [[ -n "$BUILT_APP" ]]; then
            rm -rf "$INSTALL_PATH"
            cp -R "$BUILT_APP" "$INSTALL_PATH"
            open "$INSTALL_PATH"
            echo "${GREEN}🚀 앱 실행 완료: $INSTALL_PATH${NC}"
        else
            echo "${RED}❌ 빌드 결과물을 찾을 수 없습니다${NC}"
        fi
    else
        # 오류만 출력
        echo "${RED}❌ 빌드 실패 — 오류 내용:${NC}"
        grep " error:" "$LOG" | sed 's|.*/boringNotch/||' | head -20
    fi
    echo "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

echo "${CYAN}"
echo "  ██████╗  ██████╗ ██████╗ ██╗███╗   ██╗ ██████╗"
echo "  ██╔══██╗██╔═══██╗██╔══██╗██║████╗  ██║██╔════╝"
echo "  ██████╔╝██║   ██║██████╔╝██║██╔██╗ ██║██║  ███╗"
echo "  ██╔══██╗██║   ██║██╔══██╗██║██║╚██╗██║██║   ██║"
echo "  ██████╔╝╚██████╔╝██║  ██║██║██║ ╚████║╚██████╔╝"
echo "  ╚═════╝  ╚═════╝ ╚═╝  ╚═╝╚═╝╚═╝  ╚═══╝ ╚═════╝"
echo "${NC}"
echo "${YELLOW}👀 Swift 파일 변경 감시 시작 (Ctrl+C 로 종료)${NC}"
echo "   대상: ${PROJECT_DIR}/boringNotch/**"
echo ""

# 감시 시작 — .swift 파일 저장 시마다 빌드
fswatch -o --event Updated \
    --include '\.swift$' \
    --exclude '\.git' \
    "$PROJECT_DIR/boringNotch" \
    | while read -r _; do
        build_and_reload
    done
