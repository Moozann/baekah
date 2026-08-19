import "server-only";
import { getRepo, type ApplicationRow } from "./db";
import type { Member, Party } from "./types";

export type { ApplicationRow };

export async function listMembers(): Promise<Member[]> {
  return (await getRepo()).listMembers();
}

export async function listParties(): Promise<Party[]> {
  return (await getRepo()).listParties();
}

export async function listApplications(): Promise<ApplicationRow[]> {
  return (await getRepo()).listApplications();
}

export async function getParty(id: string): Promise<Party | null> {
  return (await getRepo()).getParty(id);
}

/** 특정 파티에 지원한 멤버들. 지원한 순서를 유지한다. */
export async function getPartyMembers(partyId: string): Promise<Member[]> {
  const repo = await getRepo();
  const ids = await repo.listPartyMemberIds(partyId);
  if (ids.length === 0) return [];

  const byId = new Map((await repo.listMembers()).map((m) => [m.id, m]));
  return ids.map((id) => byId.get(id)).filter((m): m is Member => Boolean(m));
}
