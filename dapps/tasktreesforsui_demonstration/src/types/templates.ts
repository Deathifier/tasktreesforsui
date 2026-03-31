/** A single node in a tree template (local, not on-chain). */
export interface TemplateNode {
  id: string;
  name: string;
  description: string;
  children: TemplateNode[];
}

/** A saved tree template persisted in localStorage. */
export interface TreeTemplate {
  id: string;
  name: string;
  createdAt: number;
  updatedAt: number;
  root: TemplateNode;
}

export function createTemplateNode(
  name = "New Task",
  description = "",
): TemplateNode {
  return {
    id: crypto.randomUUID(),
    name,
    description,
    children: [],
  };
}

export function createTemplate(name = "New Template"): TreeTemplate {
  return {
    id: crypto.randomUUID(),
    name,
    createdAt: Date.now(),
    updatedAt: Date.now(),
    root: createTemplateNode("Root Task"),
  };
}

export function countNodes(node: TemplateNode): number {
  return 1 + node.children.reduce((sum, child) => sum + countNodes(child), 0);
}

export function getTreeDepth(node: TemplateNode): number {
  if (node.children.length === 0) return 1;
  return 1 + Math.max(...node.children.map(getTreeDepth));
}
