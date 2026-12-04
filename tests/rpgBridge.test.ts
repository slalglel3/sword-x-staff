import { describe, expect, it } from 'vitest';
import { PK_PLAYER_BYTE_SIZE } from 'diablo-109b-engine';
import { KanstinEngineBridge } from '../src/engine_bridge/rpgBridge.js';

describe('KanstinEngineBridge (diablo-109b-engine integration)', () => {
  it('loads canonical Sword x Staff catalog and starts with Iron Battleaxe at Lv.15', () => {
    const bridge = new KanstinEngineBridge();
    const report = bridge.syncEquippedLoadout(
      bridge.catalog.starter_equipped,
      bridge.catalog.hero.level,
      bridge.catalog.hero.start_gold
    );
    expect(report.heroName).toBe('펀치퀸');
    expect(report.saveHandle).toBe('PunchQueen');
    expect(report.level).toBe(15);
    expect(report.atk).toBe(17);
    expect(report.def).toBe(30);
    expect(report.maxHp).toBe(316);
    expect(report.savePayloadBytes).toBe(PK_PLAYER_BYTE_SIZE);
    expect(report.saveRoundTripOk).toBe(true);
  });

  it('upgrades Combat Power & Diablo weapon stats when equipping Crimson Staff + Demon Wings', () => {
    const bridge = new KanstinEngineBridge();
    const starter = bridge.syncEquippedLoadout(bridge.catalog.starter_equipped, 15, 78654);

    const upgraded = bridge.syncEquippedLoadout(
      {
        ...bridge.catalog.starter_equipped,
        weapon: 'staff_crimson',
        wing: 'wings_demon',
      },
      15,
      78654,
      { staff_crimson: 1 }
    );

    expect(upgraded.atk).toBeGreaterThan(starter.atk);
    expect(upgraded.def).toBeGreaterThan(starter.def);
    expect(upgraded.maxHp).toBeGreaterThan(starter.maxHp);
    expect(upgraded.combatPower).toBeGreaterThan(100000);
    expect(upgraded.diabloAnimGfx).not.toBe(starter.diabloAnimGfx);
    expect(upgraded.saveRoundTripOk).toBe(true);
  });

  it('supports Sword x Staff dual archetype switching to Astral Runeblade', () => {
    const bridge = new KanstinEngineBridge();
    const staff = bridge.syncEquippedLoadout(
      { ...bridge.catalog.starter_equipped, weapon: 'staff_crimson' },
      15,
      78654
    );
    const sword = bridge.syncEquippedLoadout(
      { ...bridge.catalog.starter_equipped, weapon: 'sword_astral' },
      16,
      80000
    );

    expect(sword.combatPower).toBeGreaterThan(staff.combatPower);
    expect(sword.diabloAnimGfx).not.toBe(staff.diabloAnimGfx);
    expect(sword.diabloMaxDamage).toBeGreaterThan(0);
    expect(sword.saveRoundTripOk).toBe(true);
  });
});
