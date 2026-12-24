/**
 * Who made a `shared_content` row.
 *
 * A copy sent by `shareRecipeCopies` names them in `copySenderId` alone, since
 * `sharedByUserId` would let the sender read the row. Everything that acts on
 * a person's shares has to look for both, one query each.
 */

import { DocumentData } from "firebase-admin/firestore";

export const COPY_SENDER_ID = "copySenderId";

export const SHARE_SENDER_FIELDS = ["sharedByUserId", COPY_SENDER_ID] as const;

export function isRecipeCopy(row: DocumentData): boolean {
  return row[COPY_SENDER_ID] !== undefined;
}

export function shareSender(row: DocumentData): unknown {
  return isRecipeCopy(row) ? row[COPY_SENDER_ID] : row.sharedByUserId;
}
