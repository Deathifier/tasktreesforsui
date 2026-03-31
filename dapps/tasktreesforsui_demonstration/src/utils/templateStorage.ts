import type { TreeTemplate } from "../types/templates";

const STORAGE_KEY = "tasktrees_templates";

export function loadTemplates(): TreeTemplate[] {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return [];
    return JSON.parse(raw) as TreeTemplate[];
  } catch {
    return [];
  }
}

export function saveTemplates(templates: TreeTemplate[]): void {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(templates));
}

export function saveTemplate(template: TreeTemplate): void {
  const templates = loadTemplates();
  const index = templates.findIndex((t) => t.id === template.id);
  if (index >= 0) {
    templates[index] = { ...template, updatedAt: Date.now() };
  } else {
    templates.push(template);
  }
  saveTemplates(templates);
}

export function deleteTemplate(id: string): void {
  const templates = loadTemplates().filter((t) => t.id !== id);
  saveTemplates(templates);
}
