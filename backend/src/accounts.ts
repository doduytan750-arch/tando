import { randomUUID } from "node:crypto";
import type { PrismaClient, User } from "@prisma/client";
import { ApiError, type Identity } from "./neon-auth";

export async function accountFor(db: PrismaClient, identity: Identity): Promise<User> {
  let user = await db.user.findUnique({where: {authSubject: identity.subject}});
  if (!user) {
    try {
      user = await db.user.create({data: {
        authSubject: identity.subject, email: identity.email, role: "CUSTOMER",
        customer: {create: {code: "KH-" + randomUUID(), name: identity.name}},
      }});
    } catch (error) {
      if (typeof error !== "object" || error === null || !("code" in error) || error.code !== "P2002") throw error;
      user = await db.user.findUnique({where: {authSubject: identity.subject}});
      if (!user) throw new ApiError(409, "account_conflict");
    }
  }
  if (!user.active || user.email !== identity.email) throw new ApiError(403, "account_unavailable");
  return user;
}
export function requireRole(user: User, role: "ADMIN" | "CUSTOMER") {
  if (user.role !== role) throw new ApiError(403, "forbidden");
}
export function publicAccount(user: User) {
  return {id: user.id, email: user.email, role: user.role};
}
