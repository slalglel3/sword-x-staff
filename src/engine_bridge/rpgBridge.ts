/**
 * @file rpgBridge.ts
 * @description Read-Only downstream adapter connecting `/home/slalglel/rpg-engine` (`diablo-109b-engine`)
 * to Kanstin Chronicles: Sword x Staff Open-World Action RPG for canonical stat sync,
 * 20 Hz simulation hooks, item equipping, and 1266B PkPlayerStruct binary save/load.
 */

import * as fs from 'node:fs';
import * as path from 'node:path';
import {
  GameEngine,
  InvBodyLoc,
  ItemIndex,
  MAXTILES,
  PK_PLAYER_BYTE_SIZE,
  PlrClass,
  buildUiViewModel,
  calcPlrInv,
  createEngineContext,
  createPlayer,
  decodePkPlayerStruct,
  encodePkPlayerStruct,
  extractCombatCues,
  initPlayer,
  packPlayerStruct,
  setPlrHandItem,
  unPackPlayerStruct,
  type EngineContext,
  type LevelAssetBundle,
} from 'diablo-109b-engine';

export interface ItemCatalogEntry {
  id: string;
  name: string;
  slot: string;
  rarity: string;
  atk?: number;
  def?: number;
  hp?: number;
  crit?: number;
  cp?: number;
  speed_bonus?: number;
  combat_mode?: string;
}

export interface GameCatalog {
  hero: {
    name: string;
    level: number;
    base_atk: number;
    base_def: number;
    base_hp: number;
    base_cp: number;
    base_crit: number;
    start_gold: number;
    start_shards: number;
  };
  items: Record<string, ItemCatalogEntry>;
  starter_equipped: Record<string, string>;
  starter_backpack: Array<{ id: string; qty: number }>;
}

export interface SyncedHeroReport {
  heroName: string;
  saveHandle: string;
  level: number;
  atk: number;
  def: number;
  maxHp: number;
  combatPower: number;
  diabloAnimGfx: number;
  diabloMinDamage: number;
  diabloMaxDamage: number;
  diabloArmorClass: number;
  diabloGold: number;
  savePayloadBytes: number;
  saveRoundTripOk: boolean;
}

function makeOpenWorldDummyBundle(): LevelAssetBundle {
  return {
    min: new Uint16Array(256 * 16),
    amp: new Uint16Array(128),
    dun: undefined,
  };
}

export function loadCatalog(catalogPath: string): GameCatalog {
  const raw = fs.readFileSync(catalogPath, 'utf-8');
  return JSON.parse(raw) as GameCatalog;
}

export class KanstinEngineBridge {
  readonly ctx: EngineContext;
  readonly engine: GameEngine;
  readonly catalog: GameCatalog;

  constructor(catalogPath = path.resolve(process.cwd(), 'godot_project/data/game_catalog.json')) {
    this.catalog = loadCatalog(catalogPath);
    const bundle = makeOpenWorldDummyBundle();
    this.ctx = createEngineContext({
      gbMaxPlayers: 1,
      assetsResolver: () => bundle,
    });
    createPlayer(this.ctx.world, 0, PlrClass.PC_SORCERER, this.ctx.hooks);
    const hero = this.ctx.world.plr[0]!;
    hero.plractive = true;
    // Diablo 1.09b PkPlayerStruct uses fixed 32-byte ASCII name
    hero._pName = 'PunchQueen';
    hero._pBaseStr = 85;
    hero._pStrength = 85;
    hero._pBaseMag = 95;
    hero._pMagic = 95;
    hero._pBaseDex = 65;
    hero._pDexterity = 65;
    hero._pBaseVit = 65;
    hero._pVitality = 65;
    this.ctx.world.gbRunGame = true;
    initPlayer(this.ctx.world, 0, true);
    this.engine = new GameEngine(this.ctx);
    this.syncEquippedLoadout(this.catalog.starter_equipped, this.catalog.hero.level, this.catalog.hero.start_gold);
  }

  syncEquippedLoadout(
    equipped: Record<string, string>,
    level: number,
    gold: number,
    weaponEnhanceLevels: Record<string, number> = {}
  ): SyncedHeroReport {
    const w = this.ctx.world;
    const hero = w.plr[0]!;
    hero._pLevel = level;
    hero._pGold = gold;

    // Map Sword x Staff weapons to Diablo 1.09b item bases for canonical engine calculation
    const weaponId = equipped.weapon ?? 'axe_iron';
    const diabloWeaponIdx =
      weaponId === 'axe_iron'
        ? ItemIndex.IDI_CLEAVER
        : weaponId === 'sword_astral'
          ? ItemIndex.IDI_GRISWOLD
          : ItemIndex.IDI_LAZSTAFF;

    setPlrHandItem(hero.InvBody[InvBodyLoc.INVLOC_HAND_LEFT]!, diabloWeaponIdx);
    hero.InvBody[InvBodyLoc.INVLOC_HAND_LEFT]!._iStatFlag = true;
    calcPlrInv(w, 0, true, this.ctx.hooks);

    // Step 1 engine tick (20 Hz) and drain events cleanly
    this.engine.stepTick();
    extractCombatCues(this.engine.drainEvents());

    // Compute Kanstin RPG display stats mirroring game_state.gd deterministically
    let atk = this.catalog.hero.base_atk + (level - 15) * 3;
    let def = this.catalog.hero.base_def + (level - 15) * 2;
    let maxHp = this.catalog.hero.base_hp + (level - 15) * 26;
    let cp = this.catalog.hero.base_cp + (level - 15) * 3800;

    for (const slot of Object.keys(equipped)) {
      const iid = equipped[slot];
      if (!iid) continue;
      const item = this.catalog.items[iid];
      if (!item) continue;
      const enh = weaponEnhanceLevels[iid] ?? 0;
      atk += (item.atk ?? 0) + enh * 4;
      def += (item.def ?? 0) + enh * 1;
      maxHp += (item.hp ?? 0) + enh * 14;
      cp += (item.cp ?? 0) + enh * 3200;
    }

    // Round-trip Phase 8 1266B PkPlayerStruct save verification
    const packed = packPlayerStruct(w, 0, false);
    const encoded = encodePkPlayerStruct(packed);
    const decoded = decodePkPlayerStruct(encoded);
    const cloneCtx = createEngineContext({ gbMaxPlayers: 1 });
    createPlayer(cloneCtx.world, 0, PlrClass.PC_SORCERER, cloneCtx.hooks);
    unPackPlayerStruct(cloneCtx.world, decoded, 0, false, cloneCtx.hooks);
    const restored = cloneCtx.world.plr[0]!;
    const roundTripOk =
      encoded.byteLength === PK_PLAYER_BYTE_SIZE &&
      restored._pName === hero._pName &&
      restored._pLevel === hero._pLevel;

    const uiVm = buildUiViewModel(this.ctx);
    void uiVm;

    return {
      heroName: this.catalog.hero.name,
      saveHandle: hero._pName,
      level,
      atk,
      def,
      maxHp,
      combatPower: cp,
      diabloAnimGfx: hero._pgfxnum,
      diabloMinDamage: hero._pIMinDam,
      diabloMaxDamage: hero._pIMaxDam,
      diabloArmorClass: hero._pIAC,
      diabloGold: hero._pGold,
      savePayloadBytes: encoded.byteLength,
      saveRoundTripOk: roundTripOk,
    };
  }
}
