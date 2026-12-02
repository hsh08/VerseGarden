import { type Firestore, type Transaction } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";

export const FENCES = "accountDeletionFences";
export const JOBS = "accountDeletionJobs";

// Keep this read in the SAME transaction as the protected write. A check before
// runTransaction leaves a window in which a deletion can start before commit.
export async function requireActiveAccounts(
  db: Firestore, transaction: Transaction, uids: string[]
): Promise<void> {
  const unique = [...new Set(uids)];
  const fences = await transaction.getAll(...unique.map(uid => db.collection(FENCES).doc(uid)));
  if (fences.some(fence => fence.exists)) {
    throw new HttpsError("failed-precondition", "Account deletion is in progress or complete.");
  }
}

export async function requireActiveAccount(db: Firestore, uid: string): Promise<void> {
  if ((await db.collection(FENCES).doc(uid).get()).exists) {
    throw new HttpsError("failed-precondition", "Account deletion is in progress or complete.");
  }
}
