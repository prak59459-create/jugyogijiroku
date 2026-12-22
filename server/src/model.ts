import { z } from 'zod';

export const ID = z.string().regex(/^[A-Za-z0-9-]{1,64}$/);
export const DATE = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);

export const Minutes = z.object({
  date: DATE,
  period: z.number().int().min(0).max(12).optional(),
  subject: z.string().max(50),
  title: z.string().max(200),
  body: z.string().max(200_000),
  conflictOf: ID.optional(),
});

export const Homework = z.object({
  minutesId: ID.optional(),
  subject: z.string().max(50),
  text: z.string().min(1).max(2000),
  due: DATE.optional(),
  done: z.boolean().default(false),
  conflictOf: ID.optional(),
});

export const SCHEMAS = { minutes: Minutes, homework: Homework } as const;
export type Kind = keyof typeof SCHEMAS;
