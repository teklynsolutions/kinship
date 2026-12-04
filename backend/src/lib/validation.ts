import { z } from 'zod';
import { badRequest } from './errors.js';

export function parse<T extends z.ZodType>(schema: T, value: unknown): z.infer<T> {
  const result = schema.safeParse(value);
  if (!result.success) {
    throw badRequest(
      'Some fields are not valid',
      result.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message })),
    );
  }
  return result.data;
}

export const uuid = z.string().uuid();
export const lat = z.number().min(-90).max(90);
export const lng = z.number().min(-180).max(180);
export const email = z.string().trim().toLowerCase().email().max(254);
export const phone = z.string().trim().regex(/^\+[1-9]\d{6,14}$/, 'Use international format, e.g. +14155550123');
export const name = z.string().trim().min(1).max(50);
export const hexColor = z.string().regex(/^#[0-9A-Fa-f]{6}$/);
