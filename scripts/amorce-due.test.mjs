import test from 'node:test';
import assert from 'node:assert/strict';
import { computeStartMinutes, isAmorceDue } from './amorce-due.mjs';

test('calcul heure d’amorce = pointe - 5h', () => {
  assert.equal(computeStartMinutes('14:00'), 9 * 60);
  assert.equal(computeStartMinutes('14:30'), 9 * 60 + 30);
  assert.equal(computeStartMinutes('03:00'), 22 * 60);
  assert.equal(computeStartMinutes('invalide'), null);
});

test('amorce désactivée → false', () => {
  const r = isAmorceDue({ amorce: { active: false, heurePointe: '14:00', fuseau: 'Europe/Paris', jours: [1, 2, 3, 4, 5] } }, new Date('2026-12-16T08:05:00Z'));
  assert.equal(r.due, false);
});

test('amorce due à 09:05 heure de Paris (08:05 UTC en hiver) pour pointe 14:00', () => {
  // 2026-12-16 est un mercredi (jour 3), UTC+1 en hiver → 08:05Z = 09:05 Paris
  const r = isAmorceDue({ amorce: { active: true, heurePointe: '14:00', fuseau: 'Europe/Paris', jours: [1, 2, 3, 4, 5] } }, new Date('2026-12-16T08:05:00Z'));
  assert.equal(r.due, true);
});

test('hors créneau (09:35 Paris pour amorce 09:00) → false', () => {
  const r = isAmorceDue({ amorce: { active: true, heurePointe: '14:00', fuseau: 'Europe/Paris', jours: [1, 2, 3, 4, 5] } }, new Date('2026-12-16T08:35:00Z'));
  assert.equal(r.due, false);
});

test('jour exclu (mercredi non sélectionné) → false', () => {
  const r = isAmorceDue({ amorce: { active: true, heurePointe: '14:00', fuseau: 'Europe/Paris', jours: [1, 2] } }, new Date('2026-12-16T08:05:00Z'));
  assert.equal(r.due, false);
});
