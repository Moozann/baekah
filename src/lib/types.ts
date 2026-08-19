export type Member = {
  id: string;
  character_id: string;
  server_id: number;
  server_name: string;
  nickname: string;
  class_name: string;
  region_name: string | null;
  level: number | null;
  combat_power: number | null;
  item_level: number | null;
  profile_image: string | null;
  note: string | null;
  region_override: boolean;
  available_slots: number[];
  created_at: string;
  updated_at: string;
  synced_at: string;
};

export type Party = {
  id: string;
  code: string;
  name: string | null;
  memo: string | null;
  sort_order: number;
  created_at: string;
};

export type PartyWithMembers = Party & {
  members: Member[];
};

/** 파티 상세에서 계산되는 시간대 겹침 구간 */
export type OverlapWindow = {
  day: number;
  startHour: number;
  endHour: number;
  count: number;
  memberIds: string[];
};
