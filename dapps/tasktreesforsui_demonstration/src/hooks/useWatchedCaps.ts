import { useState, useCallback } from "react";

const STORAGE_KEY = "tasktrees_watched_caps";

export function useWatchedCaps(): {
  watchedCaps: string[];
  addCap: (address: string) => void;
  removeCap: (address: string) => void;
} {
  const [watchedCaps, setWatchedCaps] = useState<string[]>(() => {
    try {
      const stored = localStorage.getItem(STORAGE_KEY);
      return stored ? JSON.parse(stored) : [];
    } catch {
      return [];
    }
  });

  const persist = useCallback((next: string[]) => {
    setWatchedCaps(next);
    localStorage.setItem(STORAGE_KEY, JSON.stringify(next));
  }, []);

  const addCap = useCallback(
    (address: string) => {
      const trimmed = address.trim();
      if (trimmed && !watchedCaps.includes(trimmed)) {
        persist([...watchedCaps, trimmed]);
      }
    },
    [watchedCaps, persist],
  );

  const removeCap = useCallback(
    (address: string) => {
      persist(watchedCaps.filter((a) => a !== address));
    },
    [watchedCaps, persist],
  );

  return { watchedCaps, addCap, removeCap };
}
