<script setup lang="ts">
defineProps<{
  message: string
  phase: number
}>()
</script>

<template>
  <main>
    <h1 data-testid="placeholder-heading">{{ message }}</h1>
    <p data-testid="placeholder-phase">Phase {{ phase }}</p>
  </main>
</template>
