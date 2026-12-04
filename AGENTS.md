# Kanstin Chronicles: Sword x Staff Open-World (`sword-x-staff`)

1. **로직·시뮬레이션 코어**: `/home/slalglel/rpg-engine` (`diablo-109b-engine`, strictly Read-Only) 사용 — `package.json`의 `"file:/home/slalglel/rpg-engine"` 로컬 의존성으로 스탯 계산, 장비 어픽스, 1266B `PkPlayerStruct` 바이너리 세이브/로드를 연결하고 로컬 HTTP/JSON 브릿지(`src/server.ts`) 제공.
2. **원화·UI 에셋 파이프라인**: `image-generator` + `concept-asset-studio` (`concept-asset` CLI: `extract-backdrop`, `defringe-crop`, `slice-9`, `pack-atlas`)로 주인공 초상화, 무기/날개/소모품 아이콘, 9패치 황금 프레임 산출.
3. **3D 오픈월드·액션 RPG·VFX·렌더 검증**: `blender-character-studio` (Blender 4.5.16 `bpy`로 스켈레톤 3D 주인공/무기/날개/슬라임/거미 보스/환경 프롭 `.glb` 생성) + `godot4-game-studio` (`godot_project/`, 720x1280 세로형 오픈월드 3D 액션 RPG, `render_verify.sh` 키샷 검증 및 Web HTML5 내보내기).
