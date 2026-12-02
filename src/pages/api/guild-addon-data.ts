import type { APIRoute } from 'astro';
import { getGuildAddonData, jsonResponse, errorResponse } from '../../server/service.mjs';

export const prerender = false;

export const GET: APIRoute = async ({ request }) => {
  try {
    return jsonResponse(await getGuildAddonData(request));
  } catch (error) {
    return errorResponse(error, request);
  }
};
