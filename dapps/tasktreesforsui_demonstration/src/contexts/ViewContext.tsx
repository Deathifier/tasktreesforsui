import { createContext, useContext, useState, useCallback, useMemo, type ReactNode } from "react";
import type { ViewId } from "../types/tasks";

interface ViewContextValue {
  activeView: ViewId;
  setActiveView: (v: ViewId) => void;
  /** Set a view and optionally pre-select an object by ID (e.g. navigate to Review with a specific task). */
  navigateTo: (view: ViewId, selectedId?: string) => void;
  selectedId: string | null;
}

const ViewContext = createContext<ViewContextValue | null>(null);

export function ViewProvider({ children }: { children: ReactNode }) {
  const [activeView, setActiveViewRaw] = useState<ViewId>("overview");
  const [selectedId, setSelectedId] = useState<string | null>(null);

  const setActiveView = useCallback((v: ViewId) => {
    setActiveViewRaw(v);
    setSelectedId(null);
  }, []);

  const navigateTo = useCallback((view: ViewId, id?: string) => {
    setActiveViewRaw(view);
    setSelectedId(id ?? null);
  }, []);

  const value = useMemo<ViewContextValue>(
    () => ({ activeView, setActiveView, navigateTo, selectedId }),
    [activeView, setActiveView, navigateTo, selectedId],
  );

  return <ViewContext.Provider value={value}>{children}</ViewContext.Provider>;
}

export function useView(): ViewContextValue {
  const ctx = useContext(ViewContext);
  if (!ctx) throw new Error("useView must be used inside <ViewProvider>");
  return ctx;
}
