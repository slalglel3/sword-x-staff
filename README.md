# 칸스틴 연대기: 소드 x 스탭 (Kanstin Chronicles: Sword x Staff)

참조 영상(소드 x 스탭)의 실시간 3D 셀셰이딩 애니메이션 RPG 연출·전투·장비 교체 시스템을 **단절된 맵 점프 없이 하나로 연결된 심리스(Seamless) 3D 오픈월드** 기반으로 구현한 모바일·PC 크로스플랫폼 액션 RPG입니다.

## 📱 모바일에서 바로 플레이하기
- **모바일/PC 웹 브라우저 즉시 플레이 (GitHub Pages)**: https://slalglel3.github.io/sword-x-staff/
- **안드로이드 APK 다운로드 (GitHub Releases)**: https://github.com/slalglel3/sword-x-staff/releases/latest (`sword-x-staff-android.apk`)

## 주요 구현 특징

### 1. 심리스 연결 오픈월드 (`godot_project/scripts/open_world_map.gd`)
- **맵 간 점프 제거 & 연속 지형 탐색**: 160m × 160m 연속 지형 위에서 흙길·초원·언덕·유적을 따라 끊김 없이 이동할 수 있습니다.
- **5대 연결 지역**:
  1. **여명의 숲 입구**: 시작 캠프, 나무 가로등(`OmniLight3D`), 회복의 성소(`E`)
  2. **햇살 슬라임 초원**: 초원/호박/황금 대왕 슬라임 캠프 (자동 리스폰)
  3. **수정 영혼의 숲 (동쪽 샛길)**: 수호 슬라임과 보물상자(`창공의 아즈라이트 스탭`, `심연의 마정석`, `생명의 마법 사과`)
  4. **고대 성소 유적 (서쪽 샛길)**: 이끼 낀 석벽과 숨겨진 보물상자(`성좌의 룬 블레이드`, `성광의 천사 날개`)
  5. **고대 룬 결계 투기장 (북쪽 메인 길)**: 발광하는 8개의 시안 룬 기둥으로 둘러싸인 보스 투기장 (토벌 후 각성 보스 재소환 가능)

### 2. 실시간 3D 장비 스왑 & 배낭 시스템 (`godot_project/scripts/hero_controller.gd`, `hud_controller.gd`)
- **실시간 3D 외형 교체**: 배낭에서 무기(배틀액스 ↔ 진홍 마룡 스탭 ↔ 아즈라이트 스탭 ↔ 황금 태양 지팡이 ↔ 성좌의 룬 블레이드)와 날개(흑적 악마 날개 / 성광의 천사 날개)를 장착하면 3D 캐릭터의 `WeaponSocket`/`WingSocket` 모델이 즉시 교체되고 황금 빛기둥 강화 연출과 함께 전투력이 실시간 상승합니다.
- **배낭 UI**: 2×3 장착 슬롯, 4×4 배낭 그리드, 강화(`마정석`), 회복(`사과`), 영구 축복(`거미군주 코어`), `속성 개요` 상세 모달 제공.

### 3. 액션 전투·스킬·보스 전조 시스템 (`godot_project/scripts/combat_director.gd`)
- **무기별 맞춤 전투**: 스탭 계열(유도 비전 리본), 배틀액스(근접 회전 강타), 성좌의 룬 블레이드(초고속 검기 파동).
- **스킬 & 궁극기**: 화염 다이아몬드 탄막(`1`/`Q`), 비전 추적 탄막(`2`/`E`), **태양륜 회전참 궁극기(`3`/`R`)** — 애니메이션 컷인 배너 + 바닥 황금 마법진 + 쌍둥이 화염 태양륜 회전 연타!
- **보스(심연의 각수 거미군주 · 아라크노르)**: `x90` 다중 체력바, 3종 전조 공격(시안 부채꼴 강타, 4갈래 오렌지 파멸 광선, 4원형 위험 구역 → 거대 보라색 암흑 번개 기둥), 처치 시 42개 루팅 오브 분수 드롭 + 자석 자동 회수.

### 4. 3대 스튜디오 파이프라인 & 검증
- **3D 모델/스켈레톤 (`tools/build_3d_assets.py`)**: Blender 4.5.16 LTS로 주인공, 5종 무기, 2종 날개, 3종 슬라임, 거미 보스, 소나무·유적·가로등·상자 등 `.glb` 18종 생성.
- **2D 원화·아이콘 (`tools/prepare_ui_assets.py`)**: `image-generator` + `concept-asset` CLI(`extract-backdrop`, `slice-9`)로 초상화, 컷인 배너, 16종 장비/소모품 아이콘, 9패치 고딕 황금 프레임 제작.
- **로직 코어 연동 (`src/engine_bridge/rpgBridge.ts`)**: `/home/slalglel/rpg-engine` (`diablo-109b-engine`, Read-Only)과 연결된 TypeScript 스탯·장비·`1266B PkPlayerStruct` 세이브 검증 브릿지 (`npm test`).

## 실행 및 테스트 방법

```bash
cd /home/slalglel/game/projects/sword-x-staff

# 1. 웹 브라우저에서 바로 플레이 (Godot HTML5 WebGL2 빌드)
npm run preview:web
# 브라우저에서 http://localhost:4175 접속

# 2. 네이티브 Godot 4.7 실행
/home/slalglel/.local/bin/godot4 --path godot_project

# 3. TypeScript & rpg-engine 연동 테스트 + Godot 헤드리스 검증
npm run typecheck
npm test
DISPLAY= /home/slalglel/.local/bin/godot4 --headless --path godot_project -s res://scripts/test_headless.gd
```

## 조작법 (PC & 모바일 터치 공용)
- **이동**: `WASD` / 방향키 또는 화면 좌하단 가상 아날로그 조이스틱
- **공격 / 스킬**: `J`/`Enter` (기본공격), `1`/`Q` (화염탄), `2`/`E` (추적탄 / 상자·성소 상호작용), `3`/`R` (태양륜 궁극기), `Space`/`Shift` (대시 회피), `I`/`B` (배낭 열기/닫기), 우상단 `[자동]` 버튼(자동 사냥 토글)
